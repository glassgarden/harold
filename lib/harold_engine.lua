-- params for Engine_Harold, shared with the fx mod effect (lib/mod.lua).
-- Engine units = param units: every engine command takes the param's own value (time in ms,
-- volume in dB, options as their 1-based index), so nothing is converted on the way.
-- Actions drive the engine; the host script decides when to bang / load PSETs.

local Harold = {}

Harold.specs = {
  time   = controlspec.new(50, 500, 'exp', 0, 350, 'ms', 0.005),
  feed   = controlspec.new(0, 1, 'lin', 0, 0.45, ''),
  tone   = controlspec.new(0, 1, 'lin', 0, 0.5, ''),
  mix    = controlspec.new(0, 1, 'lin', 0, 0.4, ''),
  volume = controlspec.new(-40, 12, 'lin', 0, 0, 'dB'),
  noise  = controlspec.new(0, 1, 'lin', 0, 0.2, ''),
  width  = controlspec.new(0, 1, 'lin', 0, 0.25, ''),
  cross  = controlspec.new(0, 1, 'lin', 0, 0, ''),
  send   = controlspec.new(0, 1, 'lin', 0, 0, ''),
}

-- the panel's two toggles. Option order is PSET-stable: append only, never reorder.
Harold.mod_options = { '0 off', '1 light', '2 heavy' }
Harold.comp_options = { '0 light', '1 heavy' }
Harold.field_options = { 'mono', 'stereo', 'mono > stereo' }

-- where the delay starts to sing (FEED, small-signal loop gain 1) for a TONE setting, measured
-- from the engine's NRT renders (test/onset.sh). Keep in step with Engine_Harold's FEED/TONE.
Harold.ONSET = { 0.59, 0.66, 0.87, 0.71, 0.65 } -- tone 0, 0.25, 0.5, 0.75, 1
function Harold.onset(tone)
  local x = util.clamp(tone, 0, 1) * 4
  local i = math.min(math.floor(x), 3)
  local f = x - i
  return Harold.ONSET[i + 1] * (1 - f) + Harold.ONSET[i + 2] * f
end

-- the loop's small-signal gain relative to the threshold: 1 = right on the edge of feedback
function Harold.loop(feed, tone) return feed / Harold.onset(tone) end

local function pct(p) return string.format('%d%%', math.floor(p:get() * 100 + 0.5)) end

-- param formatters; feed's needs the id of the TONE param it sits with
Harold.fmt = {
  pct = pct,
  time = function(p) return string.format('%d ms', math.floor(p:get() + 0.5)) end,
  feed = function(tone_id)
    return function(p)
      local v = p:get()
      if v <= 0.005 then return 'one repeat' end
      local tone = params.lookup[tone_id] and params:get(tone_id) or 0.5
      local g = Harold.loop(v, tone)
      if g >= 1 then return string.format('%d%% sings', math.floor(v * 100 + 0.5)) end
      if g >= 0.93 then return string.format('%d%% edge', math.floor(v * 100 + 0.5)) end
      return pct(p)
    end
  end,
  tone = function(p)
    local v = p:get()
    if math.abs(v - 0.5) < 0.01 then return 'mid dip' end
    local amt = math.floor(math.abs(v - 0.5) * 200 + 0.5)
    return string.format('%s %d%%', v < 0.5 and 'dark' or 'bright', amt)
  end,
  mix = function(p)
    local v = p:get()
    if v <= 0.005 then return 'dry' end
    if v >= 0.995 then return 'wet' end
    return string.format('%d%% wet', math.floor(v * 100 + 0.5))
  end,
  volume = function(p) return string.format('%+.1f dB', p:get()) end,
}
local fmt = Harold.fmt

-- the controls that the effect (lib/mod.lua) shares with the script: id = the engine control.
-- tone_id: the TONE param this set's FEED formatter reads
function Harold.controls(tone_id)
  local specs = Harold.specs
  return {
    { id = 'time', name = 'time', spec = specs.time, formatter = fmt.time },
    { id = 'feed', name = 'feed', spec = specs.feed, formatter = fmt.feed(tone_id) },
    { id = 'tone', name = 'tone', spec = specs.tone, formatter = fmt.tone },
    { id = 'volume', name = 'volume', spec = specs.volume, formatter = fmt.volume },
    { id = 'mod', name = 'modulation (M)', type = 'option', options = Harold.mod_options, default = 2 },
    { id = 'comp', name = 'compression (C)', type = 'option', options = Harold.comp_options, default = 1 },
    { id = 'noise', name = 'bbd noise', spec = specs.noise, formatter = pct },
    { id = 'field', name = 'field', type = 'option', options = Harold.field_options, default = 2 },
    { id = 'width', name = 'width', spec = specs.width, formatter = pct },
    { id = 'cross', name = 'cross feed', spec = specs.cross, formatter = pct },
  }
end

-- put the input monitor back to the user's system MIX setting
function Harold.restore_monitor()
  local db = params.lookup['monitor_level'] and params:get('monitor_level') or norns.state.mix.monitor
  audio.level_monitor(util.dbamp(db))
end

-- the fx mod (sixolet/fx, the sonocircuit fork or vehka's rack) is installed in dust/code/fx;
-- mods load at boot, so is_loaded() is true only when it's enabled and norns has restarted since
function Harold.fx_mod_loaded()
  local ok, mods = pcall(require, 'core/mods')
  return ok and type(mods) == 'table' and mods.is_loaded ~= nil and mods.is_loaded('fx') or false
end

function Harold.add_params(on_change)
  local function changed() if on_change then on_change() end end
  local function add(id, p)
    if p.type == 'option' then
      params:add_option(id, p.name, p.options, p.default)
    else
      params:add_control(id, p.name, p.spec, p.formatter)
    end
    params:set_action(id, function(v) engine[p.key or p.id](v); changed() end)
  end
  local by_id = {}
  for _, p in ipairs(Harold.controls('harold_tone')) do by_id[p.id] = p end

  params:add_separator('harold_panel', 'HAROLD')
  add('harold_time', by_id.time)
  add('harold_feed', by_id.feed)
  add('harold_tone', by_id.tone)
  add('harold_mix', { id = 'mix', name = 'mix', spec = Harold.specs.mix, formatter = fmt.mix })
  add('harold_volume', by_id.volume)
  add('harold_mod', by_id.mod)
  add('harold_comp', by_id.comp)

  params:add_separator('harold_inside', 'INSIDE')
  add('harold_noise', by_id.noise)
  add('harold_field', by_id.field)
  add('harold_width', by_id.width)
  add('harold_cross', by_id.cross)
  params:add_option('harold_trails', 'bypass trails', { 'off', 'on' }, 2)
  params:set_action('harold_trails', function(i) engine.trails(i - 1); changed() end)
  -- the system input monitor sends dry input straight to the outputs, beside the engine;
  -- muting it here never writes the saved system mix level (see Harold.restore_monitor)
  params:add_option('harold_monitor', 'dry monitor', { 'muted', 'system level' }, 1)
  params:set_action('harold_monitor', function(i)
    if i == 1 then audio.level_monitor(0) else Harold.restore_monitor() end
    changed()
  end)
  params:add_binary('harold_bypass', 'bypass', 'toggle', 0)
  params:set_action('harold_bypass', function(v) engine.bypass(v); changed() end)

  -- sends to the fx mod's "send a" / "send b" effects; inserts need nothing from us
  if Harold.fx_mod_loaded() then
    params:add_separator('harold_fx', 'FX SENDS')
    add('harold_send_a', { id = 'send_a', name = 'send a', spec = Harold.specs.send, formatter = pct })
    add('harold_send_b', { id = 'send_b', name = 'send b', spec = Harold.specs.send, formatter = pct })
  end
end

return Harold
