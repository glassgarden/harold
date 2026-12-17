-- harold as an effect for the norns fx mod (vehka/fx, sixolet/fx or the sonocircuit fork):
-- puts the delay on any script's output (insert) or on its send a / send b.
-- Enable both "fx" and "harold" in SYSTEM > MODS, then restart. The SuperCollider side is
-- lib/FxHarold.sc. The effect's params appear in every script, in the "fx harold" group, and on
-- the SYSTEM > MODS > HAROLD page (lib/mod_menu.lua).

local mods = require 'core/mods'

local NAME = mods.this_name -- the folder name, normally "harold"
local SUBPATH = '/fx_harold' -- must match FxHarold.subPath

-- without the fx framework there's nothing to plug into: stay quiet rather than fail the mod load.
-- The SYSTEM > MODS page (lib/mod_menu.lua) is registered either way, so it can say why.
local unavailable
if not util.file_exists(_path.code .. 'fx/lib/fx.lua') then
  unavailable = { 'needs the fx mod:', 'install it in dust/code/fx' }
elseif not mods.is_enabled('fx') then
  unavailable = { 'needs the fx mod:', 'enable fx, then restart' }
end
local page = require(NAME .. '/lib/mod_menu')(unavailable)
mods.menu.register(NAME, page)
if unavailable then
  print(NAME .. ': ' .. table.concat(unavailable, ' ') .. '; the harold effect is off')
  return {}
end

local Fx = require 'fx/lib/fx'
local Harold = require(NAME .. '/lib/harold_engine')

-- the effect's params: id = the engine control (values go to SC unconverted). Everything but
-- MIX and bypass: the slot's dry/wet and "none" do those jobs.
local DECL = Harold.controls('fx_harold_tone')

-- vehka/fx (the rack) has a declarative API: it makes the group, slot, dry/wet ("fx_harold_mix")
-- and bypass itself, adds the params after the script's init, restores them and places the unit.
-- SC side: the native unit \harold (FxHarold.rackField). Param IDs are fx_harold_<id>.
if Fx.register then
  local unit = Fx.register { name = 'harold', title = 'fx harold', params = DECL }
  -- the mods page's live readings: tele is a control of the unit's synth, not a param
  local core = require 'fx/lib/core'
  page.telemetry = function(on) core.set('harold', 'tele', on and 1 or 0) end
  print(NAME .. ': registered with the fx rack')
  return unit
end

-- sixolet/fx and the sonocircuit fork (v1): our own params, added after the script's init
local FxHarold = Fx:new { subpath = SUBPATH }

local function send(key, val)
  osc.send({ 'localhost', 57120 }, SUBPATH .. '/set', { key, val })
end

page.telemetry = function(on) send('tele', on and 1 or 0) end

-- every param here except the slot's own pair, so they can be banged after the script's init
local ids = {}

-- param IDs are stable (PSET/PMAP): keep them. 12 params in the group.
function FxHarold:add_params()
  ids = {}
  params:add_group('fx_harold', 'fx harold', 2 + #DECL)
  -- slot ("fx_harold_slot") and its dry/wet ("fx_harold_slot_drywet", shown for insert only)
  self:add_slot('fx_harold_slot', 'slot')
  for _, p in ipairs(DECL) do
    local id = 'fx_harold_' .. p.id
    if p.type == 'option' then
      params:add_option(id, p.name, p.options, p.default)
    else
      params:add_control(id, p.name, p.spec, p.formatter)
    end
    params:set_action(id, function(v) send(p.id, v) end)
    table.insert(ids, id)
  end
end

-- After the script's init (its PSET loading and bang are done), so our values are sent here.
-- The name sorts after the fx mod's own "_fx mod post init", which builds the groups and adds the
-- "fx" separator. The slot is banged too: a new script starts at "none", which also clears a slot
-- left over from the previous script (its synth went with the old fx groups).
mods.hook.register('script_post_init', 'fx harold post init', function()
  FxHarold:add_params()
  for _, id in ipairs(ids) do params:lookup_param(id):bang() end
  params:lookup_param('fx_harold_slot_drywet'):bang()
  params:lookup_param('fx_harold_slot'):bang()
end)

return FxHarold
