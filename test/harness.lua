-- the harold script against the real norns paramset/controlspec, with a mocked engine,
-- screen, polls and clock. usage: lua harness.lua <norns core dir> <project dir> <data dir>
local CORE, PROJ = arg[1], arg[2]
math.pow = math.pow or function(a, b) return a ^ b end
NOW = 100
_norns = { get_time = function() return math.floor(NOW), math.floor((NOW % 1) * 1e6) end }
audio = { level_monitor = function(l) MON = l end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }
-- a fresh data dir per run (arg[3], from run_tests.sh), so no old session file leaks in
local DATA = arg[3] or (os.tmpname() .. '.d/')
os.execute('rm -rf "' .. DATA .. '" && mkdir -p "' .. DATA .. '"')
norns = { state = { data = DATA, mix = { monitor = -6 } }, pmap = { data = {} } }
local ParamSet = require 'core/paramset'
params = ParamSet.new()
local sent = {}
engine = setmetatable({}, { __index = function(_, k) return function(...) sent[k] = { ... } end end })
local nprim, texts = 0, {}
screen = setmetatable({
  level = function(l) assert(math.type(l) == 'integer' and l >= 0 and l <= 15, 'bad level ' .. tostring(l)) end,
}, { __index = function(_, k) return function(...)
  nprim = nprim + 1
  local a = { ... }
  for _, v in ipairs(a) do if type(v) == 'number' then assert(v == v, 'NaN to screen.' .. k) end end
  if k:find('^text') and k ~= 'text_extents' then texts[#texts + 1] = a[1] end
end end })
local polls = {}
poll = { set = function(name, cb) local p = { cb = cb, start = function() end, stop = function() end }; polls[name] = p; return p end }
local clocks = {}
clock = { run = function(f) clocks[#clocks + 1] = f; return #clocks end, cancel = function() end, sleep = function() end }
function include(p) return dofile(PROJ .. '/' .. p .. '.lua') end
-- pretend the fx mod is enabled so the FX SENDS params get created
package.loaded['core/mods'] = { is_loaded = function(n) return n == 'fx' end }
local function shown() texts = {}; redraw(); return table.concat(texts, ' | ') end

dofile(PROJ .. '/harold.lua')
params = ParamSet.new()   -- a fresh param set per script load, like norns
init(); assert(MON == 0, 'monitor not muted')
for _, n in ipairs { 'time', 'feed', 'tone', 'mix', 'volume', 'mod', 'comp', 'noise', 'field', 'width',
  'cross', 'trails', 'bypass' } do
  assert(sent[n], 'engine.' .. n .. ' not banged')
end
-- engine units = param units
assert(math.abs(sent.time[1] - 350) < 1e-6 and sent.volume[1] == 0, 'time in ms, volume in dB')
assert(sent.mod[1] == 2 and sent.comp[1] == 1 and sent.field[1] == 2, 'option indexes, 1-based: light / light / stereo')
assert(sent.trails[1] == 1 and sent.bypass[1] == 0)
assert(sent.send_a and sent.send_b and sent.send_a[1] == 0, 'fx sends not banged at 0')
params:set('harold_send_a', 0.5); assert(sent.send_a[1] == 0.5)
print('OK banged, fx sends', params:string('harold_send_a'))

-- the threshold table and the formatters
local H = include('lib/harold_engine')
assert(H.onset(0.5) == 0.87 and H.onset(0) == 0.59 and H.onset(1) == 0.65, 'onset table ends')
assert(H.onset(0.125) > 0.59 and H.onset(0.125) < 0.66, 'onset interpolates')
params:set('harold_tone', 0.5); params:set('harold_feed', 0.95)
assert(params:string('harold_feed'):find('sings'), 'feed past the threshold says so: ' .. params:string('harold_feed'))
params:set('harold_feed', 0.82); assert(params:string('harold_feed'):find('edge'), params:string('harold_feed'))
params:set('harold_tone', 0); assert(params:string('harold_feed'):find('sings'), 'dark tone lowers the threshold')
params:set('harold_feed', 0); assert(params:string('harold_feed') == 'one repeat')
params:set('harold_tone', 0.5); assert(params:string('harold_tone') == 'mid dip')
params:set('harold_tone', 0.1); assert(params:string('harold_tone') == 'dark 80%', params:string('harold_tone'))
params:set('harold_time', 50); assert(params:string('harold_time') == '50 ms')
params:set('harold_time', 500); assert(params:string('harold_time') == '500 ms')
params:set('harold_mix', 0); assert(params:string('harold_mix') == 'dry')
print('OK formatters', params:string('harold_time'), params:string('harold_tone'), params:string('harold_mix'))

local t = 0
local function feed()
  t = t + 1
  local env = math.exp(-(t % 40) / 8)
  polls.mm_rec.cb(0.3 * env); polls.mm_out.cb(0.2 * env); polls.mm_bright.cb(env)
  polls.mm_gr.cb(0.3 * env); polls.mm_wow.cb(0.02 * math.sin(t * 0.2))
end
local function frames(n) for i = 1, n do feed(); redraw() end end
frames(50)
-- E1 is TIME on every page
local before = params:get('harold_time')
NOW = NOW + 0.1; enc(1, -10); assert(params:get('harold_time') < before, 'E1 should turn TIME')
assert(shown():find('TIME'), 'TIME shows after E1')
-- every page, both encoders, full sweeps both ways
for p = 1, 3 do
  for i = 1, 120 do enc(2, 1); enc(3, 1); enc(1, 1); redraw() end
  for i = 1, 240 do enc(2, -1); enc(3, -1); enc(1, -1); redraw() end
  key(2, 1); key(2, 0)
end
-- K2 cycles: back on page 1
NOW = NOW + 0.1; enc(2, 1); assert(shown():find("FEED"), 'page 1 is FEED/TONE')
key(2, 1); key(2, 0); enc(3, 1); assert(shown():find('VOLUME'), 'page 2 is MIX/VOLUME')
key(2, 1); key(2, 0)
enc(2, 5); assert(params:string('harold_mod') == '2 heavy', 'page 3 E2: M')
enc(3, 5); assert(params:string('harold_comp') == '1 heavy' and sent.comp[1] == 2, 'page 3 E3: C')
assert(shown():find('M'))
key(2, 1); key(2, 0)
print('OK pages', params:string('harold_mod'), params:string('harold_comp'))
-- K3: bypass
key(3, 1); key(3, 0); assert(params:get('harold_bypass') == 1 and sent.bypass[1] == 1); frames(10)
NOW = NOW + 10; assert(shown():find('bypass'), 'bypass shows when the values have gone')
key(3, 1); assert(params:get('harold_bypass') == 0)
for i = 1, 3 do params:set('harold_field', i); frames(3) end
assert(sent.field[1] == 3 and params:string('harold_field') == 'mono > stereo')
params:set('harold_trails', 1); assert(sent.trails[1] == 0)
for _, id in ipairs { 'harold_time', 'harold_feed', 'harold_tone', 'harold_mix', 'harold_volume',
  'harold_noise', 'harold_width', 'harold_cross' } do
  print(id, params:string(id))
end
cleanup()
print('OK prims', nprim)

-- the animation clock: 600 frames with bypass in the middle, every setting combination
clock.sleep = coroutine.yield
params = ParamSet.new()
init(); assert(MON == 0, 'monitor not muted')
local co = coroutine.wrap(clocks[#clocks])
for i = 1, 600 do
  feed()
  if i == 300 then key(3, 1) end
  if i == 400 then key(3, 1) end
  if i % 50 == 0 then
    params:set('harold_mod', (i // 50) % 3 + 1)
    params:set('harold_comp', (i // 150) % 2 + 1)
    params:set('harold_tone', (i % 7) / 6)
    params:set('harold_feed', (i % 11) / 10)
    params:set('harold_time', 50 + (i % 13) * 37)
  end
  co()
end
print('OK clock frames, monitor muted while running', MON)
params:set('harold_time', 123); params:set('harold_field', 3); params:set('harold_bypass', 1)
params:set('harold_mod', 3)
cleanup()
assert(MON and MON > 0, 'monitor not restored'); print('OK monitor restored', MON)

-- session: a fresh script instance restores the settings, with bypass forced off
assert(util.file_exists(DATA .. 'session.pset'), 'session not written')
params = ParamSet.new(); sent = {}
dofile(PROJ .. '/harold.lua')
init()
assert(math.abs(params:get('harold_time') - 123) < 1, 'time not restored: ' .. params:get('harold_time'))
assert(params:get('harold_field') == 3 and params:get('harold_mod') == 3, 'options not restored')
assert(params:get('harold_bypass') == 0 and sent.bypass[1] == 0, 'bypass should start off')
assert(sent.field[1] == 3 and sent.mod[1] == 3, 'restored values should reach the engine')
print('OK session restored', params:string('harold_time'), params:string('harold_field'))
cleanup()
