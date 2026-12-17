-- lib/mod.lua (the fx mod effect) against the real norns paramset and the fx mod's lib/fx.lua.
-- usage: lua mod_harness.lua <norns core dir> <project dir> <fx mod checkout> [preview out dir]
local CORE, PROJ, FX, OUT = arg[1], arg[2], arg[3], arg[4]
math.pow = math.pow or function(a, b) return a ^ b end
NOW = 100
_norns = { get_time = function() return math.floor(NOW), math.floor((NOW % 1) * 1e6) end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }
norns = { state = { data = '/tmp/' }, pmap = { data = {} } }
local ParamSet = require 'core/paramset'

-- dust/code layout: <code>/harold (this project) and <code>/fx
local CODE = os.tmpname() .. '.code/'
os.execute('mkdir -p "' .. CODE .. '" && ln -s "' .. PROJ .. '" "' .. CODE .. 'harold" && ln -s "' .. FX .. '" "' .. CODE .. 'fx"')
_path = { code = CODE }
package.path = CODE .. '?.lua;' .. package.path

local osc_out = {}
osc = { send = function(to, path, args) osc_out[#osc_out + 1] = { path, args[1], args[2] } end }
-- the script's own osc handler, which the page must chain and give back
local script_osc = {}
local function script_event(path) script_osc[#script_osc + 1] = path end
local hooks = {}
local enabled = { fx = true }
local menu, exited, redraws = nil, 0, 0
package.loaded['core/mods'] = {
  this_name = 'harold',
  is_enabled = function(n) return enabled[n] == true end,
  hook = { register = function(which, name, fn) hooks[which .. ':' .. name] = fn end },
  menu = {
    register = function(name, m) assert(name == 'harold'); menu = m end,
    redraw = function() redraws = redraws + 1; menu.redraw() end,
    exit = function() exited = exited + 1 end,
  },
}

-- screen: valid levels, no NaNs; logs the draw calls for raster.py when a preview is wanted
local log, texts = nil, {}
screen = setmetatable({
  text_extents = function(t) return #tostring(t) * 4, 6 end,
}, { __index = function(_, k) return function(...)
  local a = { ... }
  if k == 'level' then assert(math.type(a[1]) == 'integer' and a[1] >= 0 and a[1] <= 15, 'bad level ' .. tostring(a[1])) end
  for _, v in ipairs(a) do if type(v) == 'number' then assert(v == v, 'NaN to screen.' .. k) end end
  if k:find('^text') then texts[#texts + 1] = a[1] end
  if log then local t = { k }; for _, v in ipairs(a) do t[#t + 1] = tostring(v) end; log:write(table.concat(t, '\t'), '\n') end
end end })
local function draw(name)
  texts = {}
  if OUT and name then log = io.open(OUT .. '/' .. name .. '.txt', 'w') end
  menu.redraw()
  if log then log:close(); log = nil end
  return table.concat(texts, ' | ')
end

local function load_mod()
  for k in pairs(package.loaded) do if k:find('^harold/') then package.loaded[k] = nil end end
  hooks = {}
  return require 'harold/lib/mod'
end

-- fx mod not enabled: the mod loads, registers nothing
enabled.fx = false
load_mod()
assert(next(hooks) == nil, 'hooks registered without the fx mod')
assert(menu, 'menu page not registered without the fx mod')
assert(draw('menu_nofx'):find('enable fx'), 'menu should say fx is off')
menu.enc(3, 1); menu.key(3, 1); menu.key(2, 1); assert(exited == 1, 'K2 should exit')
print('OK quiet without the fx mod enabled; menu says why')

enabled.fx = true
load_mod()
params = ParamSet.new() -- no script running yet
assert(draw('menu_noscript'):find('no script'), 'menu should ask for a script')
menu.enc(2, 1); menu.enc(3, 1); menu.key(3, 1)
local post = hooks['script_post_init:fx harold post init']
assert(post, 'post init hook missing')
assert('fx harold post init' > '_fx mod post init', 'must run after the fx mod builds its groups')

local KEYS = { 'time', 'feed', 'tone', 'volume', 'mod', 'comp', 'noise', 'field', 'width', 'cross', 'drywet' }
-- two script loads in a row, each with a fresh param set (as norns does)
for run = 1, 2 do
  params = ParamSet.new()
  osc_out = {}
  post()
  local slot, last_slot_msg
  local set = {}
  for i, m in ipairs(osc_out) do
    if m[1] == '/fx_harold/slot' then slot = i; last_slot_msg = m[2]
    else assert(m[1] == '/fx_harold/set', 'bad path ' .. m[1]); set[m[2]] = m[3] end
  end
  assert(last_slot_msg == 'none', 'slot not reset to none')
  assert(slot == #osc_out, 'slot must be sent after the values')
  for _, k in ipairs(KEYS) do assert(set[k] ~= nil, k .. ' not sent on load') end
  assert(math.abs(set.time - 350) < 1e-6 and set.volume == 0 and set.mod == 2 and set.comp == 1 and set.field == 2,
    'raw defaults wrong')
  local g = params:lookup_param('fx_harold')
  local gi = params.lookup['fx_harold']
  assert(g.n == 12 and gi + g.n == params.count, 'group count ' .. g.n .. ' vs ' .. (params.count - gi) .. ' params')
  print('OK run ' .. run .. ': ' .. g.n .. ' params, defaults sent, slot none')
end

osc_out = {}
params:set('fx_harold_slot', 4)
params:set('fx_harold_volume', -6)
params:set('fx_harold_time', 120)
params:set('fx_harold_mod', 3)
params:set('fx_harold_field', 1)
local got = {}
for _, m in ipairs(osc_out) do got[m[2]] = m[3] end
assert(osc_out[1][2] == 'insert', 'slot insert not sent')
assert(got.volume == -6 and math.abs(got.time - 120) < 0.5 and got.mod == 3 and got.field == 1,
  'raw values not sent as they are')
assert(not params.hidden[params.lookup['fx_harold_slot_drywet']], 'dry/wet hidden on insert')
for _, id in ipairs { 'fx_harold_time', 'fx_harold_feed', 'fx_harold_tone', 'fx_harold_volume', 'fx_harold_noise',
  'fx_harold_width', 'fx_harold_cross' } do
  for d = 1, 300 do params:delta(id, 1) end
  for d = 1, 600 do params:delta(id, -1) end
  assert(type(params:string(id)) == 'string')
end
params:set('fx_harold_tone', 0); params:set('fx_harold_feed', 0.7)
assert(params:string('fx_harold_feed'):find('sings'), 'feed formatter reads the effect tone: ' .. params:string('fx_harold_feed'))
print('OK actions', params:string('fx_harold_volume'), params:string('fx_harold_time'), params:string('fx_harold_feed'))

-- the SYSTEM > MODS page edits the same params
params:set('fx_harold_slot', 1); params:set('fx_harold_time', 300); params:set('fx_harold_feed', 0.55)
params:set('fx_harold_tone', 0.5)
osc_out = {}
local shown = draw()
assert(shown:find('TIME') and shown:find('none'), 'panel: ' .. shown)
menu.enc(2, -10) -- to SLOT
for i = 1, 3 do menu.enc(3, 1) end
assert(params:string('fx_harold_slot') == 'insert', 'E3 on SLOT should reach insert')
assert(osc_out[#osc_out][2] == 'insert')
draw('menu_slot')
menu.enc(2, 1) -- TIME
local before = params:get('fx_harold_time')
menu.enc(3, 5); assert(params:get('fx_harold_time') > before, 'E3 should raise time')
menu.enc(2, 3) -- MIX
menu.enc(3, -10); assert(draw():find('MIX'))
draw('menu_mix')
menu.enc(2, 10); assert(draw():find('C'), 'E2 should stop at the last control')
for i = 1, 8 do
  menu.enc(2, -10); menu.enc(2, i - 1)
  for d = 1, 200 do menu.enc(3, 1) end
  for d = 1, 400 do menu.enc(3, -1) end
end
params:set('fx_harold_slot', 2)
menu.enc(2, -10); menu.enc(2, 4) -- MIX
assert(draw():find('insert only'), 'MIX outside insert should say so')
local m0 = params:get('fx_harold_mod')
menu.key(3, 1); menu.key(3, 0)
assert(params:get('fx_harold_mod') == m0 % 3 + 1, 'K3 should step M')
params:set('fx_harold_slot', 4); params:set('fx_harold_time', 300); params:set('fx_harold_feed', 0.6)
params:set('fx_harold_mod', 2); params:set('fx_harold_volume', 0)
menu.enc(2, -10); menu.enc(2, 2) -- FEED
draw('menu_feed')

-- live: opening the page turns telemetry on and chains osc.event; readings move the tape
osc.event = script_event
osc_out = {}
menu.init()
assert(osc_out[1][1] == '/fx_harold/set' and osc_out[1][2] == 'tele' and osc_out[1][3] == 1, 'telemetry not switched on')
assert(osc.event ~= script_event, 'osc.event not chained')
osc.event('/some/script/path', {}); assert(script_osc[1] == '/some/script/path', 'script osc not passed on')
local r0 = redraws
for i = 1, 60 do
  NOW = NOW + 0.04
  local since = i % 50
  local k = since // 8
  local lvl = 0.4 * 0.6 ^ k * math.exp(-(since % 8) / 2)
  osc.event('/fx_harold/tele', { lvl, k > 0 and lvl or 0, math.max(0, 1 - k * 0.2), lvl * 0.5, 0.006 * math.sin(i * 0.2) })
end
assert(redraws - r0 == 60, 'each reading should redraw')
assert(#script_osc == 1, 'telemetry leaked to the script')
draw('menu_live')
params:set('fx_harold_feed', 0.95)
for i = 1, 30 do NOW = NOW + 0.04; osc.event('/fx_harold/tele', { 0.15, 0.15, 0.8, 0.4, 0.02 * math.sin(i) }) end
draw('menu_sings')
-- still: no readings for a while
NOW = NOW + 2
menu.enc(3, 0)
params:set('fx_harold_slot', 1); menu.enc(2, 0)
draw('menu_off')
osc_out = {}
menu.deinit()
assert(osc_out[1][2] == 'tele' and osc_out[1][3] == 0, 'telemetry not switched off')
assert(osc.event == script_event, 'osc.event not given back')
local n = redraws
osc.event('/fx_harold/tele', { 0, 0, 0, 0, 0 }); assert(redraws == n, 'closed page redrew')
print('OK live page: telemetry on/off, osc.event chained and restored, still view')
print('OK mods menu: ' .. redraws .. ' redraws, ' .. draw())
os.execute('rm -rf "' .. CODE .. '"')
print('OK mod harness')
