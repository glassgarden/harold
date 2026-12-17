-- harold
-- a dark analogue delay:
-- compressor, tone and BBD
-- in the loop, a filter that
-- darkens every repeat
--
-- v1.0.0
--
-- E1: time
-- E2/E3: the lit pair
-- K2: next pair
--     (feed·tone, mix·volume,
--      M·C toggles)
-- K3: bypass
--
-- more in PARAMS > INSIDE
--
-- wallow in luxury,
-- self-righteousness and filth.

engine.name = 'Harold'

local Harold = include('lib/harold_engine')
local UI = include('lib/harold_ui')

local FPS = 30
local HOT = 2.5          -- seconds the values stay up after a turn
local KNOB_Y = 57

local PAGES = {
  { 'harold_feed', 'harold_tone' },
  { 'harold_mix', 'harold_volume' },
  { 'harold_mod', 'harold_comp' },
}
local LABELS = {
  harold_time = 'TIME', harold_feed = 'FEED', harold_tone = 'TONE', harold_mix = 'MIX',
  harold_volume = 'VOLUME', harold_mod = 'M', harold_comp = 'C',
}
-- the knob strip, left to right: the big TIME first (E1), then the four small knobs (adjacent pairs)
local KNOBS = {
  { id = 'harold_feed', x = 25 }, { id = 'harold_tone', x = 41 },
  { id = 'harold_mix', x = 57 }, { id = 'harold_volume', x = 73 },
}
local TOGGLE_X, TIME_X, LED_X = 85, 8, 120

local page = 1
local touched = {}       -- util.time() of the last turn, per param id
local ui = UI.new(FPS)
local ui_clock
local polls = {}

-- session: every setting is saved on exit and restored on the next start, in its own file
-- (not a numbered PSET, and it doesn't touch the PSET menu's "last" pointer)
local function session_file() return norns.state.data .. 'session.pset' end
local session_ready = false   -- only save after a complete init

local function bypassed() return params:get('harold_bypass') == 1 end
local function hot(id) return touched[id] ~= nil and (util.time() - touched[id]) < HOT end

local function state()
  return {
    time = params:get('harold_time'),
    feed = params:get('harold_feed'),
    tone = params:get('harold_tone'),
    off = bypassed(),
  }
end

-------------------------------------------------------------------------------
-- drawing

-- the values of what was just turned, over a black box between the reels
local function draw_values()
  -- the lit pair, or TIME alone if it was turned last (two rows at most: the tape is below)
  local rows = {}
  local a, b = PAGES[page][1], PAGES[page][2]
  local pair = math.max(touched[a] or -1, touched[b] or -1)
  if hot('harold_time') and touched['harold_time'] > pair then
    rows = { 'harold_time' }
  elseif hot(a) or hot(b) then
    rows = { a, b }
  end
  if #rows == 0 then
    if bypassed() then
      screen.level(6)
      screen.move(64, 9)
      screen.text_center('bypass')
    end
    return
  end
  screen.level(0)
  screen.rect(24, 0, 80, 9 * #rows + 2)
  screen.fill()
  for row, id in ipairs(rows) do
    local y = 7 + (row - 1) * 9
    local h = hot(id)
    screen.level(h and 15 or 5)
    screen.move(26, y)
    screen.text(LABELS[id])
    screen.level(h and 15 or 4)
    screen.move(102, y)
    screen.text_right(params:string(id))
  end
end

local function knob(x, r, id, on, b)
  local a = math.pi * 0.75 + params:get_raw(id) * math.pi * 1.5
  screen.level(on and (b and 6 or 12) or 3)
  UI.circle(x, KNOB_Y, r)
  screen.stroke()
  screen.level(on and 15 or 5)
  screen.move(x, KNOB_Y)
  screen.line(x + math.cos(a) * r, KNOB_Y + math.sin(a) * r)
  screen.stroke()
end

local function draw_panel(b)
  local lit = {}
  for _, id in ipairs(PAGES[page]) do lit[id] = true end
  for _, k in ipairs(KNOBS) do knob(k.x, 4, k.id, lit[k.id], b) end
  knob(TIME_X, 6, 'harold_time', hot('harold_time'), b)
  ui:draw_toggles(TOGGLE_X, KNOB_Y - 5, params:get('harold_mod'), params:get('harold_comp'), page == 3, b)
  -- the LED: lit while the effect is on
  UI.circle(LED_X, KNOB_Y + 4, 1.5)
  if b then
    screen.level(3)
    screen.stroke()
  else
    screen.level(15)
    screen.fill()
  end
  -- marker under the lit pair
  local x0, x1
  if page == 3 then x0, x1 = TOGGLE_X - 1, TOGGLE_X + 23
  else
    for _, k in ipairs(KNOBS) do
      if k.id == PAGES[page][1] then x0 = k.x - 5 end
      if k.id == PAGES[page][2] then x1 = k.x + 5 end
    end
  end
  screen.level(b and 3 or 6)
  screen.move(x0, 63.5)
  screen.line(x1, 63.5)
  screen.stroke()
end

function redraw()
  local b = bypassed()
  local st = state()
  screen.clear()
  screen.aa(0)
  screen.line_width(1)
  ui:draw_transport(st)
  ui:draw_gauge(st, Harold)
  draw_values()
  draw_panel(b)
  screen.update()
end

-------------------------------------------------------------------------------
-- input

function enc(n, d)
  local id
  if n == 1 then id = 'harold_time' else id = PAGES[page][n - 1] end
  params:delta(id, d)
  touched[id] = util.time()
end

function key(n, z)
  if z ~= 1 then return end
  if n == 2 then
    page = page % #PAGES + 1
    local now = util.time()
    for _, id in ipairs(PAGES[page]) do touched[id] = now end
  elseif n == 3 then
    params:set('harold_bypass', bypassed() and 0 or 1)
  end
end

-------------------------------------------------------------------------------
-- lifecycle

local function start_polls()
  local vis = ui.vis
  local sinks = {
    mm_rec = function(v) vis.rec = v end,
    mm_out = function(v) vis.out = v end,
    mm_bright = function(v) vis.bright = v end,
    mm_gr = function(v) vis.gr = v end,
    mm_wow = function(v) vis.wow = v end,
  }
  for name, fn in pairs(sinks) do
    local p = poll.set(name, fn)
    if p then
      p.time = 1 / FPS
      p:start()
      table.insert(polls, p)
    else
      print('harold: missing poll ' .. name)
    end
  end
end

function init()
  Harold.add_params()
  -- startup policy: restore the last session if there is one, else defaults; then apply once.
  -- bypass always starts off, so the script never loads silently bypassed
  if util.file_exists(session_file()) then params:read(session_file(), true) end
  params:set('harold_bypass', 0, true)
  params:bang()
  session_ready = true
  -- show the first page's values for a moment
  local now = util.time()
  for _, id in ipairs(PAGES[page]) do touched[id] = now end

  start_polls()
  ui_clock = clock.run(function()
    while true do
      clock.sleep(1 / FPS)
      ui:tick(state())
      redraw()
    end
  end)
end

function cleanup()
  -- params still exist here (core resets them after cleanup); SLEEP runs this too
  if session_ready then params:write(session_file()) end
  if ui_clock then clock.cancel(ui_clock); ui_clock = nil end
  for _, p in ipairs(polls) do p:stop() end
  polls = {}
  -- core doesn't reset the input monitor between scripts: hand it back
  Harold.restore_monitor()
end
