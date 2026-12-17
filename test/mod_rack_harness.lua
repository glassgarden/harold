-- lib/mod.lua and the mods menu page against the vehka/fx rack (v2 branch): the rack's own
-- core builds the params from our declaration, like its script_post_init does.
-- usage: lua mod_rack_harness.lua <norns core dir> <project dir> <vehka fx checkout>
local CORE, PROJ, FX = arg[1], arg[2], arg[3]
math.pow = math.pow or function(a, b) return a ^ b end
_norns = { get_time = function() return 100, 0 end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }
local CODE = os.tmpname() .. '.code/'
local DATA = os.tmpname() .. '.data/'
os.execute('mkdir -p "' .. CODE .. '" "' .. DATA .. '" && ln -s "' .. PROJ .. '" "' .. CODE .. 'harold" && ln -s "' .. FX .. '" "' .. CODE .. 'fx"')
_path = { code = CODE, data = DATA, dust = DATA }
norns = { state = { data = DATA, name = 'test' }, pmap = { data = {} } }
package.path = CODE .. '?.lua;' .. package.path
local ParamSet = require 'core/paramset'
params = ParamSet.new()

local osc_out = {}
osc = { send = function(to, path, args) osc_out[#osc_out + 1] = { path, table.unpack(args or {}) } end }
clock = { run = function() return 1 end, cancel = function() end, get_tempo = function() return 120 end }
audio = setmetatable({}, { __index = function() return function() end end })
softcut = setmetatable({}, { __index = function() return function() end end })
screen = setmetatable({ text_extents = function(t) return #tostring(t) * 4, 6 end },
  { __index = function() return function() end end })
local menu
package.loaded['core/mods'] = {
  this_name = 'harold',
  is_enabled = function(n) return n == 'fx' end,
  is_loaded = function(n) return n == 'fx' end,
  hook = { register = function() end },
  menu = { register = function(name, m) if name == 'harold' then menu = m end end,
    redraw = function() menu.redraw() end, exit = function() end },
}

local unit = require 'harold/lib/mod'
local core = require 'fx/lib/core'
assert(core.units.harold == unit and not unit.legacy, 'not a native rack unit')
assert(core.units.fx_harold == nil, 'v1 unit registered too')
print('OK native rack unit: ' .. #unit.params .. ' params declared')

core.enabled = true
core.add_params()
for _, id in ipairs { 'fx_harold_slot', 'fx_harold_mix', 'fx_harold_bypass', 'fx_harold_time', 'fx_harold_feed',
  'fx_harold_tone', 'fx_harold_volume', 'fx_harold_mod', 'fx_harold_comp', 'fx_harold_noise', 'fx_harold_field',
  'fx_harold_width', 'fx_harold_cross' } do
  assert(params.lookup[id], 'missing param ' .. id)
end
print('OK rack params', params:string('fx_harold_time'), params:string('fx_harold_feed'), params:string('fx_harold_mod'))

local function last_set(key)
  for i = #osc_out, 1, -1 do
    local m = osc_out[i]
    if m[1] == '/fx/set' and m[2] == 'harold' and m[3] == key then return m[4] end
  end
end
osc_out = {}
params:set('fx_harold_volume', -6)
params:set('fx_harold_mod', 3)
params:set('fx_harold_time', 120)
params:set('fx_harold_feed', 0.7)
assert(math.abs(last_set('volume') + 6) < 1e-6 and last_set('mod') == 3, 'raw values under the engine keys')
assert(math.abs(last_set('time') - 120) < 0.5 and math.abs(last_set('feed') - 0.7) < 1e-6)
print('OK /fx/set keys are the engine controls, values raw')

assert(menu, 'menu not registered')
menu.redraw()
osc_out = {}
menu.enc(2, -10)
for i = 1, 3 do menu.enc(3, 1) end
assert(params:get('fx_harold_slot') == 4, 'slot not insert')
local placed = false
for _, m in ipairs(osc_out) do if m[1] == '/fx/slot' and m[4] == 'harold' then placed = true end end
assert(placed, 'insert did not place the unit in the rack')
menu.enc(2, 4) -- MIX
local before = params:get('fx_harold_mix')
menu.enc(3, -10)
assert(params:get('fx_harold_mix') < before, 'MIX should edit fx_harold_mix')
for i = 1, 8 do
  menu.enc(2, -10); menu.enc(2, i - 1)
  for d = 1, 100 do menu.enc(3, 1) end
  for d = 1, 200 do menu.enc(3, -1) end
end
menu.key(3, 1)
osc_out = {}
menu.init(); assert(last_set('tele') == 1, 'rack telemetry not switched on')
menu.deinit(); assert(last_set('tele') == 0, 'rack telemetry not switched off')
print('OK mods menu on the rack: slot places the unit, MIX is fx_harold_mix')
os.execute('rm -rf "' .. CODE .. '" "' .. DATA .. '"')
print('OK rack harness')
