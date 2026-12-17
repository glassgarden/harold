-- SYSTEM > MODS > HAROLD: the fx mod effect's panel (lib/mod.lua), with the script's tape transport.
-- E2 picks a control, E3 changes it, K3 steps the M switch, K2 goes back. (E1 belongs to the
-- system menu.) It edits the real fx_harold_* params, so PSETs and PMAP stay in step.
--
-- Live: while the page is open it switches the effect's telemetry on (menu.telemetry, set by
-- lib/mod.lua), and SuperCollider sends /fx_harold/tele (rec, out, bright, gr, wow) about 25 times
-- a second. Each message moves the tape and redraws the page, so there's no timer of our own (the
-- rack's page does its meters the same way). osc.event belongs to the script, so the page chains
-- it while open and puts it back on close.
-- Still: with the slot at none, or no readings arriving, the tape stands still.

local mods = require 'core/mods'
local Harold = require(mods.this_name .. '/lib/harold_engine')
local UI = require(mods.this_name .. '/lib/harold_ui')

-- what the effect's controls are called on the panel, in E2 order
local ITEMS = {
  { id = 'fx_harold_slot', label = 'SLOT' },
  { id = 'fx_harold_time', label = 'TIME', x = 8, r = 6 },
  { id = 'fx_harold_feed', label = 'FEED', x = 25 },
  { id = 'fx_harold_tone', label = 'TONE', x = 41 },
  -- the slot's dry/wet: v1 frameworks (our add_slot) and the vehka/fx rack name it differently
  { ids = { 'fx_harold_slot_drywet', 'fx_harold_mix' }, label = 'MIX', x = 57 },
  { id = 'fx_harold_volume', label = 'VOLUME', x = 73 },
  { id = 'fx_harold_mod', label = 'M', toggle = 1 },
  { id = 'fx_harold_comp', label = 'C', toggle = 2 },
}
local MIX = 5
local KNOB_Y = 57
local TOGGLE_X, LED_X = 85, 120
local STALE = 0.5 -- seconds without readings before the page stands still

-- unavailable: nil when the effect can run, else the reason, shown instead of the panel
return function(unavailable)
  local sel = 2 -- start on TIME: the slot is a deliberate choice
  local ui = UI.new(25)
  local open = false
  local last_tele = nil -- util.time() of the last reading

  local menu = {}
  menu.telemetry = function() end -- replaced by lib/mod.lua once the fx framework is known

  -- the param id of an item, for items whose id depends on the fx framework
  local function pid(item)
    if item.id then return item.id end
    for _, id in ipairs(item.ids) do
      if params.lookup[id] then return id end
    end
    return item.ids[1]
  end

  local function ready()
    return unavailable == nil and params.lookup['fx_harold_slot'] ~= nil and params.lookup[pid(ITEMS[MIX])] ~= nil
  end
  local function is_insert() return params:get('fx_harold_slot') == 4 end
  local function slot_on() return params:get('fx_harold_slot') ~= 1 end
  local function live() return last_tele ~= nil and (util.time() - last_tele) < STALE end

  local function state()
    return {
      time = params:get('fx_harold_time'),
      feed = params:get('fx_harold_feed'),
      tone = params:get('fx_harold_tone'),
      off = not slot_on(),
      stopped = not live(),
    }
  end

  -- readings from SC, via osc.event while the page is open
  local previous -- the script's osc.event, if it has one
  local function on_osc(path, args, from)
    if path == '/fx_harold/tele' then
      if open and ready() then
        local v = ui.vis
        v.rec = tonumber(args[1]) or 0
        v.out = tonumber(args[2]) or 0
        v.bright = tonumber(args[3]) or 0
        v.gr = tonumber(args[4]) or 0
        v.wow = tonumber(args[5]) or 0
        last_tele = util.time()
        ui:tick(state())
        mods.menu.redraw()
      end
    elseif previous then
      previous(path, args, from)
    end
  end
  -- osc.event is one slot that belongs to the script: chain what is there, and look again on
  -- every input in case a script was started meanwhile
  local function listen()
    if osc.event ~= on_osc then
      previous = osc.event
      osc.event = on_osc
    end
  end
  local function unlisten()
    if osc.event == on_osc then
      osc.event = previous
    end
    previous = nil
  end

  local function message(lines)
    screen.level(15)
    screen.move(64, 12)
    screen.text_center('HAROLD')
    screen.level(5)
    for i, l in ipairs(lines) do
      screen.move(64, 26 + i * 10)
      screen.text_center(l)
    end
  end

  -- between the reels: the selected control and its value, the slot underneath
  local function draw_header()
    local item = ITEMS[sel]
    if sel ~= 1 then
      local value = params:string(pid(item))
      if sel == MIX and not is_insert() then value = 'insert only' end
      screen.level(6)
      screen.move(26, 7)
      screen.text(item.label)
      screen.level(15)
      screen.move(102, 7)
      screen.text_right(value)
    else
      screen.level(6)
      screen.move(64, 7)
      screen.text_center('HAROLD')
    end
    local slot = 'slot ' .. params:string('fx_harold_slot')
    screen.level(sel == 1 and 15 or (slot_on() and 8 or 3))
    screen.move(64, 16)
    screen.text_center(slot)
    if sel == 1 then
      local w = screen.text_extents(slot)
      screen.move(64 - w / 2, 18.5)
      screen.line(64 + w / 2, 18.5)
      screen.stroke()
    end
  end

  local function draw_panel(off)
    for i, item in ipairs(ITEMS) do
      if item.x then
        local r = item.r or 4
        local on = sel == i
        local dim = i == MIX and not is_insert()
        local a = math.pi * 0.75 + params:get_raw(pid(item)) * math.pi * 1.5
        screen.level(on and (off and 8 or 12) or (dim and 1 or 3))
        UI.circle(item.x, KNOB_Y, r)
        screen.stroke()
        screen.level(on and 15 or (dim and 2 or 5))
        screen.move(item.x, KNOB_Y)
        screen.line(item.x + math.cos(a) * r, KNOB_Y + math.sin(a) * r)
        screen.stroke()
      end
    end
    local hi = ITEMS[sel].toggle ~= nil
    ui:draw_toggles(TOGGLE_X, KNOB_Y - 5, params:get('fx_harold_mod'), params:get('fx_harold_comp'), hi, off)
    -- the LED: lit when the effect is in a slot
    UI.circle(LED_X, KNOB_Y + 4, 1.5)
    if off then
      screen.level(3)
      screen.stroke()
    else
      screen.level(15)
      screen.fill()
    end
    -- marker under the selected control
    local item = ITEMS[sel]
    if sel ~= 1 then
      local x0, x1
      if item.toggle then
        x0 = TOGGLE_X - 1 + (item.toggle - 1) * 14
        x1 = x0 + 10
      else
        local r = item.r or 4
        x0, x1 = item.x - r - 1, item.x + r + 1
      end
      screen.level(6)
      screen.move(x0, 63.5)
      screen.line(x1, 63.5)
      screen.stroke()
    end
  end

  function menu.init()
    open = true
    last_tele = nil
    listen()
    menu.telemetry(true)
  end

  function menu.deinit()
    open = false
    menu.telemetry(false)
    unlisten()
  end

  function menu.key(n, z)
    if z ~= 1 then return end
    if n == 2 then
      mods.menu.exit()
    elseif n == 3 and ready() then
      params:set('fx_harold_mod', params:get('fx_harold_mod') % 3 + 1)
      mods.menu.redraw()
    end
  end

  function menu.enc(n, d)
    if not ready() then return end
    listen()
    if n == 2 then
      sel = util.clamp(sel + d, 1, #ITEMS)
    elseif n == 3 then
      local was_off = not slot_on()
      params:delta(pid(ITEMS[sel]), d)
      -- a slot that just came on needs telemetry again (it's a new synth on v1 frameworks)
      if sel == 1 and was_off and slot_on() then menu.telemetry(true) end
    end
    mods.menu.redraw()
  end

  function menu.redraw()
    screen.clear()
    screen.aa(0)
    screen.line_width(1)
    if unavailable then
      message(unavailable)
    elseif not ready() then
      message({ 'no script running:', 'load one to use the effect' })
    else
      local st = state()
      ui:draw_transport(st)
      ui:draw_gauge(st, Harold)
      draw_header()
      draw_panel(st.off)
    end
    screen.update()
  end

  return menu
end
