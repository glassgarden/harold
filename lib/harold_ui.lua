-- the tape transport, shared by the script (harold.lua) and the SYSTEM > MODS page
-- (lib/mod_menu.lua). There's no tape in the pedal, but it's the picture its sound asks for:
--
--   two reels, the tape running left to right at a fixed speed past a record head and a play
--   head that slides with TIME (as on an Echoplex): the gap between the heads is TIME. What's
--   written on the tape between them is what's in the delay line right now, so every echo passes
--   under the play head as you hear it. The tape winds from the left reel's pack onto the right's
--   (a spool lasts about four minutes, then they swap), and the emptier reel spins faster. The writing is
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

local HIST = 96

-- the tape's speed, px per second: slow enough to follow a trail of repeats by eye
UI.TAPE_PPS = 48
-- the tape packs: radius from the hub (empty) to nearly the flange (full), and a spool's length
UI.PACK_MIN, UI.PACK_MAX = 3.5, 8.5
UI.SPOOL = 240 * UI.TAPE_PPS -- px: four minutes of tape
UI.GUIDE_X = { 19, 109 }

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

-- the head gap in pixels for a delay time (ms): how far the tape moves in that time,
-- 50 ms .. 500 ms -> 2.4 .. 24 px
function UI.gap(ms)
  return util.clamp(ms, 50, 500) / 1000 * UI.TAPE_PPS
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
    pos = UI.SPOOL * 0.3, -- tape played, px (a spool starts a third of the way through)
    glow = 0,      -- play head, instant rise, slow fall
    frame = 0,
  }, UI)
end

-- tape speed in px per reading: a blip written now reaches the play head after TIME
function UI:speed()
  return UI.TAPE_PPS / self.rate
end

-- one reading: shift the tape, turn the reels
function UI:tick(st)
  local v = self.vis
  self.frame = self.frame + 1
  if not st.stopped then
    self.head = self.head % HIST + 1
    self.hist[self.head] = { st.off and 0 or UI.norm(v.rec), v.bright or 0 }
    local sp = self:speed() * (1 + (v.wow or 0) * 6)
    self.pos = self.pos + sp
    -- each reel turns as fast as the tape leaves (or reaches) its pack: the emptier one spins faster
    local packs = self:packs()
    self.spin[1] = self.spin[1] + sp / packs[1]
    self.spin[2] = self.spin[2] + sp / packs[2]
  end
  local o = UI.norm(v.out)
  self.glow = o > self.glow and o or self.glow * 0.85
end

-- the two packs' radii: the tape's area is conserved, so they don't change at the same rate
function UI:packs()
  local f = (self.pos % UI.SPOOL) / UI.SPOOL
  local a0, a1 = UI.PACK_MIN ^ 2, UI.PACK_MAX ^ 2
  return { math.sqrt(a0 + (1 - f) * (a1 - a0)), math.sqrt(a0 + f * (a1 - a0)) }
end

-- the play head's x: TIME's gap, wandering with the modulation (exaggerated to be seen)
function UI:play_x(st)
  -- (at the shortest times the heads would touch: keep the play head just clear of the record head)
  return UI.REC_X + math.max(UI.gap(st.time) * (1 + (self.vis.wow or 0) * 6), 4)
end

-- a reel: the tape pack, the flange's rim, three spokes turning over the pack, the hub
local function reel(x, y, a, pack, off)
  local r = UI.REEL_R
  screen.level(off and 1 or 2)
  UI.circle(x, y, pack)
  screen.fill()
  screen.level(off and 2 or 5)
  UI.circle(x, y, r)
  screen.stroke()
  screen.level(off and 3 or 8)
  for k = 0, 2 do
    local t = a + k * 2 * math.pi / 3
    screen.move(x + math.cos(t) * 2.5, y + math.sin(t) * 2.5)
    screen.line(x + math.cos(t) * (r - 1), y + math.sin(t) * (r - 1))
  end
  screen.stroke()
  screen.level(off and 4 or 11)
  UI.circle(x, y, 2.5)
  screen.fill()
  screen.level(0)
  screen.rect(x - 0.5, y - 0.5, 1, 1)
  screen.fill()
end

-- reels, tape, heads and what's written on the tape
function UI:draw_transport(st)
  local off = st.off
  local ty = UI.TAPE_Y
  local packs = self:packs()
  local gl, gr = UI.GUIDE_X[1], UI.GUIDE_X[2]
  -- reels: turning clockwise, left to right
  reel(UI.REEL_X[1], UI.REEL_Y, self.spin[1], packs[1], off)
  reel(UI.REEL_X[2], UI.REEL_Y, self.spin[2], packs[2], off)

  -- the tape: off the bottom of the left pack, round a guide roller, past the heads as a ribbon,
  -- round the other roller and up onto the right pack (so its angle follows the packs)
  screen.level(off and 1 or 4)
  screen.move(UI.REEL_X[1] + 0.5, UI.REEL_Y + packs[1])
  screen.line(gl, ty - 1)
  screen.move(gr, ty - 1)
  screen.line(UI.REEL_X[2] - 0.5, UI.REEL_Y + packs[2])
  screen.stroke()
  screen.level(1)
  screen.rect(gl, ty - 1, gr - gl, 3)
  screen.fill()
  screen.level(off and 1 or 3)
  screen.move(gl, ty - 1.5)
  screen.line(gr, ty - 1.5)
  screen.move(gl, ty + 2.5)
  screen.line(gr, ty + 2.5)
  screen.stroke()
  screen.level(off and 2 or 6)
  UI.circle(gl, ty, 2)
  screen.stroke()
  UI.circle(gr, ty, 2)
  screen.stroke()

  -- the writing: entry k (k readings old) sits k * speed px past the record head.
  -- Batched by level, so it's at most 15 fills
  local px = self:play_x(st)
  local sp = self:speed()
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
  screen.rect(UI.REC_X - 1, ty + 4, 3, 3)
  screen.fill()
  screen.level(util.clamp(math.floor(3 + self.glow * 12 + 0.5), 1, 15))
  screen.rect(math.floor(px) - 1, ty + 4, 3, 3)
  screen.fill()
  -- the gap between them: TIME
  screen.level(off and 1 or 2)
  screen.move(UI.REC_X + 2, ty + 5.5)
  screen.line(math.floor(px) - 1, ty + 5.5)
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
