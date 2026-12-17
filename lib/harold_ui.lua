-- the tape transport, shared by the script (harold.lua) and the SYSTEM > MODS page
-- (lib/mod_menu.lua). There's no tape in the pedal, but it's the picture its sound asks for:
--
--   two reels, the tape running left to right past a record head and a play head. The gap
--   between the heads is TIME; what's written on the tape between them is what's in the delay
--   line right now, so every echo passes under the play head as you hear it. The writing is
--   what goes into the delay (after the compressor), bright while the VCF is open and dimmer as
--   it closes, so a trail of repeats reads as a row of blips that grow smaller and darker.
--   The M modulation wobbles the play head and the reels; under the tape, the FEED gauge shows
--   how close the loop is to running away (the notch is the threshold, which TONE moves).
--
-- The caller keeps one UI object, feeds it the engine's readings (ui.vis, the mm_* polls or the
-- effect's telemetry) and calls ui:tick(st) once per reading, then the draw functions, with:
--   st = { time = ms, feed = 0..1, tone = 0..1, off = bool, stopped = bool }
-- (off: bypassed or not in a slot; stopped: the reels stand still)

local UI = {}
UI.__index = UI

UI.REEL_R = 10
UI.REEL_Y = 15
UI.REEL_X = { 12, 116 }
UI.TAPE_Y = 33
UI.REC_X = 27
UI.TAPE_END = 104
UI.GAUGE_Y = 43
UI.GAUGE_X0, UI.GAUGE_X1 = 27, 101
UI.GAUGE_MAX = 1.3 -- the loop gain at the gauge's right end (1 = the threshold)

local HIST = 64

-- cairo's arc joins the pen's last position (e.g. the end of some text) to the
-- circle with a straight line; start the pen on the circle so nothing stray is drawn
function UI.circle(x, y, r)
  screen.move(x + r, y)
  screen.circle(x, y, r)
end

-- level 0..1 from an amplitude: -60 dBFS .. -6 dBFS
function UI.norm(a)
  if not a or a <= 0 then return 0 end
  return util.clamp((20 * math.log(a, 10) + 60) / 54, 0, 1)
end

-- the head gap in pixels for a delay time (ms): log scale, 50 ms .. 500 ms -> 6 .. 34 px
function UI.gap(ms)
  return 6 + 28 * util.clamp(math.log(ms / 50) / math.log(10), 0, 1)
end

-- rate: readings per second (the script's frame rate, or the telemetry rate)
function UI.new(rate)
  local h = {}
  for i = 1, HIST do h[i] = { 0, 0 } end
  return setmetatable({
    rate = rate or 30,
    vis = { rec = 0, out = 0, bright = 0, gr = 0, wow = 0 },
    hist = h,      -- ring of { written level 0..1, VCF brightness 0..1 }, newest at head
    head = 1,
    spin = { 0, 0 }, -- reel angles
    glow = 0,      -- play head, instant rise, slow fall
    frame = 0,
  }, UI)
end

-- tape speed in px per reading, so that a blip written now reaches the play head after TIME
function UI:speed(ms)
  return UI.gap(ms) / (ms / 1000 * self.rate)
end

-- one reading: shift the tape, turn the reels
function UI:tick(st)
  local v = self.vis
  self.frame = self.frame + 1
  if not st.stopped then
    self.head = self.head % HIST + 1
    self.hist[self.head] = { st.off and 0 or UI.norm(v.rec), v.bright or 0 }
    local sp = self:speed(st.time) * (1 + (v.wow or 0) * 6)
    -- the supply reel (full) turns slower than the take-up reel... a little, for life
    self.spin[1] = self.spin[1] + sp / (UI.REEL_R * 1.1)
    self.spin[2] = self.spin[2] + sp / (UI.REEL_R * 0.9)
  end
  local o = UI.norm(v.out)
  self.glow = o > self.glow and o or self.glow * 0.85
end

-- the play head's x: TIME's gap, wandering with the modulation (exaggerated to be seen)
function UI:play_x(st)
  return UI.REC_X + UI.gap(st.time) * (1 + (self.vis.wow or 0) * 6)
end

local function reel(x, y, a, lvl)
  local r = UI.REEL_R
  screen.level(lvl)
  UI.circle(x, y, r)
  screen.stroke()
  UI.circle(x, y, 2)
  screen.stroke()
  for k = 0, 2 do
    local t = a + k * 2 * math.pi / 3
    screen.move(x + math.cos(t) * 3, y + math.sin(t) * 3)
    screen.line(x + math.cos(t) * (r - 2), y + math.sin(t) * (r - 2))
  end
  screen.stroke()
end

-- reels, tape, heads and what's written on the tape
function UI:draw_transport(st)
  local off = st.off
  local ty = UI.TAPE_Y
  -- reels: turning clockwise, left to right
  reel(UI.REEL_X[1], UI.REEL_Y, self.spin[1], off and 2 or 6)
  reel(UI.REEL_X[2], UI.REEL_Y, self.spin[2], off and 2 or 6)

  -- the tape path: off the bottom of the left reel, round a guide, past the heads, up again
  screen.level(off and 1 or 3)
  screen.move(UI.REEL_X[1] - 0.5, UI.REEL_Y + UI.REEL_R)
  screen.line(19, ty + 0.5)
  screen.line(109, ty + 0.5)
  screen.line(UI.REEL_X[2] + 0.5, UI.REEL_Y + UI.REEL_R)
  screen.stroke()

  -- the writing: entry k (k readings old) sits k * speed px past the record head.
  -- Batched by level, so it's at most 15 fills
  local px = self:play_x(st)
  local sp = self:speed(st.time)
  local w = math.max(1, math.floor(sp + 0.5))
  local by_level = {}
  for k = 0, HIST - 1 do
    local x = UI.REC_X + k * sp
    if x > UI.TAPE_END then break end
    local e = self.hist[(self.head - 1 - k) % HIST + 1]
    local n = e[1]
    if n > 0.02 then
      -- between the heads: in the delay now; past the play head: already heard, dimmer
      local lvl = math.floor((2 + n * 13) * (0.35 + 0.65 * e[2]) * (x > px and 0.55 or 1) + 0.5)
      lvl = util.clamp(lvl, 1, 15)
      local h = math.floor(1 + n * 6 + 0.5)
      by_level[lvl] = by_level[lvl] or {}
      table.insert(by_level[lvl], { math.floor(x), h })
    end
  end
  for lvl = 1, 15 do
    local list = by_level[lvl]
    if list then
      screen.level(off and math.min(lvl, 3) or lvl)
      for _, r in ipairs(list) do
        screen.rect(r[1], ty - r[2] + 1, math.min(w, UI.TAPE_END - r[1] + 1), r[2] * 2 - 1)
      end
      screen.fill()
    end
  end

  -- heads, under the tape: record (lit by what's written) and play (lit by what's heard)
  local rec = off and 0 or UI.norm(self.vis.rec)
  screen.level(util.clamp(math.floor(3 + rec * 12 + 0.5), 1, 15))
  screen.rect(UI.REC_X - 1, ty + 3, 3, 3)
  screen.fill()
  screen.level(util.clamp(math.floor(3 + self.glow * 12 + 0.5), 1, 15))
  screen.rect(math.floor(px) - 1, ty + 3, 3, 3)
  screen.fill()
  -- the gap between them: TIME
  screen.level(off and 1 or 2)
  screen.move(UI.REC_X + 2, ty + 4.5)
  screen.line(math.floor(px) - 1, ty + 4.5)
  screen.stroke()
end

-- the FEED gauge: the loop gain against its threshold (the notch). Past the notch it sings
function UI:draw_gauge(st, Harold)
  local g = Harold.loop(st.feed, st.tone)
  local x0, x1, y = UI.GAUGE_X0, UI.GAUGE_X1, UI.GAUGE_Y
  local span = x1 - x0
  local notch = x0 + span / UI.GAUGE_MAX
  local fill = x0 + span * util.clamp(g / UI.GAUGE_MAX, 0, 1)
  screen.level(1)
  screen.rect(x0, y, span, 2)
  screen.fill()
  if fill > x0 then
    local sings = g >= 1
    local lvl = st.off and 2 or (sings and (self.frame % 8 < 4 and 15 or 10) or (g >= 0.93 and 9 or 5))
    screen.level(lvl)
    screen.rect(x0, y, fill - x0, 2)
    screen.fill()
  end
  screen.level(st.off and 3 or 8)
  screen.move(math.floor(notch) + 0.5, y - 2)
  screen.line(math.floor(notch) + 0.5, y + 4)
  screen.stroke()
end

-- the M and C toggles as on the panel: a lever in a slot, M three positions, C two.
-- x: left edge; hi: highlighted (being edited)
function UI:draw_toggles(x, y, mod, comp, hi, off)
  local items = { { 'M', mod, 3 }, { 'C', comp, 2 } }
  for i, it in ipairs(items) do
    local bx = x + (i - 1) * 14
    screen.level(hi and 15 or (off and 3 or 6))
    screen.move(bx, y + 6)
    screen.text(it[1])
    -- the slot, then the lever: up = highest position (as the panel's labels read)
    screen.level(hi and 6 or 2)
    screen.move(bx + 7.5, y)
    screen.line(bx + 7.5, y + 7)
    screen.stroke()
    local pos = it[2] - 1
    local ly = it[3] == 3 and ({ 5, 3, 0 })[pos + 1] or ({ 5, 0 })[pos + 1]
    -- the C lever brightens with the compressor's gain reduction
    local lit = (it[1] == 'C' and not off) and math.floor(self.vis.gr * 10 + 0.5) or 0
    screen.level(util.clamp((hi and 15 or (off and 4 or 9)) + lit, 1, 15))
    screen.rect(bx + 6, y + ly, 3, 2)
    screen.fill()
  end
end

return UI
