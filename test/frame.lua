-- renders screen previews: logs the draw calls of chosen frames for raster.py
-- usage: lua frame.lua <norns core dir> <project dir> <out dir>
local CORE, PROJ, OUT = arg[1], arg[2], arg[3]
math.pow = math.pow or function(a, b) return a ^ b end
NOW = 100
_norns = { get_time = function() return math.floor(NOW), math.floor((NOW % 1) * 1e6) end }
audio = { level_monitor = function() end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'; tab = require 'lib/tabutil'; controlspec = require 'core/controlspec'
os.execute('mkdir -p "' .. OUT .. '/framedata"')
norns = { state = { data = OUT .. '/framedata/', mix = { monitor = 0 } }, pmap = { data = {} } }
_menu = { binarystates = { triggered = {}, on = {} } }
params = require('core/paramset').new()
engine = setmetatable({}, { __index = function() return function() end end })
local log
screen = setmetatable({}, { __index = function(_, k) return function(...)
  if log then local t = { k }; for _, v in ipairs({ ... }) do t[#t + 1] = tostring(v) end; log:write(table.concat(t, '\t'), '\n') end end end })
local polls = {}
poll = { set = function(name, cb) local p = { cb = cb, start = function() end, stop = function() end }; polls[name] = p; return p end }
local clocks = {}
clock = { run = function(f) clocks[#clocks + 1] = f; return 1 end, cancel = function() end, sleep = coroutine.yield }
function include(p) return dofile(PROJ .. '/' .. p .. '.lua') end
math.randomseed(7)
dofile(PROJ .. '/harold.lua')
init()
local co = coroutine.wrap(clocks[1])
-- a played note every 2 s; its repeats every TIME, each FEED quieter and darker
local t = 0
local function run(n, opts)
  opts = opts or {}
  for i = 1, n do
    t = t + 1
    NOW = NOW + 1 / 30
    local ms = params:get('harold_time')
    local per = math.max(1, math.floor(ms / 1000 * 30 + 0.5))
    local g = opts.sing and 1 or params:get('harold_feed')
    local since = t % 60
    local k = since // per                       -- which repeat we're in
    local att = math.exp(-(since % per) / 2)
    local lvl = (opts.sing and 0.15 or 0.4 * g ^ k) * att
    if opts.sing then lvl = 0.12 + 0.03 * math.sin(t) end
    polls.mm_rec.cb(lvl); polls.mm_out.cb(k > 0 and lvl or 0)
    polls.mm_bright.cb(opts.sing and 0.8 or math.max(0, 1 - k * 0.2))
    polls.mm_gr.cb(lvl * 0.8)
    local depth = ({ 0, 0.006, 0.025 })[params:get('harold_mod')]
    polls.mm_wow.cb(depth * math.sin(t * 0.13))
    co()
  end
end
local function shot(name) log = io.open(OUT .. '/' .. name .. '.txt', 'w'); redraw(); log:close(); log = nil end
params:set('harold_time', 300); params:set('harold_feed', 0.6)
run(54); shot('play')
-- the README picture: a trail of repeats between and past the heads, no values over it
NOW = NOW + 5; run(52); shot('hero')
params:set('harold_time', 60); run(50); shot('short')
params:set('harold_time', 500); params:set('harold_feed', 0.75); params:set('harold_mod', 3); run(57); shot('long_heavy')
params:set('harold_feed', 0.95); params:set('harold_tone', 0.5); run(30, { sing = true }); shot('sings')
params:set('harold_mod', 2); params:set('harold_feed', 0.6)
enc(2, 1); run(1); shot('values')
key(2, 1); key(2, 0); key(2, 1); key(2, 0); run(1); shot('toggles')
NOW = NOW + 5; key(3, 1); run(30); shot('bypass')
