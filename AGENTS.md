# AGENTS.md: harold

A norns script with a custom SuperCollider engine: a **dark analogue (BBD) delay**, after the signal
flow of the Fairfield Circuitry _Meet Maude_ pedal. A compressor, a tone stage, a BBD line and an
envelope-controlled low pass all sit in the feedback loop, doubled for stereo. The screen is an
animated tape transport. The same folder is also an fx mod effect, with a live SYSTEM > MODS page.

The name is deliberately not "Meet Maude": it's an homage, not the product (Harold and Maude). Keep
Fairfield's name only in the README credit. Siblings with the same structure and conventions:
`../householder` (closest), `../wilco` (the live MODS page with telemetry), `../shallows`. When in
doubt, do what they do.

## Status (2026-12-18)

- v1.0.0, written in one session. The user runs a norns shield (stable 260102 / v2.9.4) with
  vehka/fx (the rack).
- **First hardware run (2026-12-18):** harold registers as a native rack unit (`dust/data/fx/units.lua`)
  and was placed as an insert on rachim. That broke scsynth: rachim already holds about 6.5 MB of the
  stock 8 MB real-time pool (two `Fverb2` at 3,244,536 bytes each, read from the plugin), and harold's
  next allocation ran it out. scsynth retried the failing command every cycle (23,000+ `alloc failed`
  lines, no reply to `/status`), and the output looped a stale block as a buzz until a reboot. See
  lesson 4. Fixed two ways: harold's lines went from 0.75 to 0.65 s (`23ec1cd`, about 0.3 MB in all),
  and the user's norns now gives scsynth 64 MB (`-m 65536`). That comes from the `crone-memsize` patch
  in `../norns-patches`, which a boot service reapplies after norns updates. The user opened the
  upstream PR themselves (monome doesn't take LLM-written code). Stock norns still has 8 MB: the
  README explains the buzz and the fix.
- **CPU on the Pi (2026-12-18, measured with scsynth `/status`):** rachim alone averages 57%
  (peaks 81%); with harold in the rack 68% (peaks 95%: occasional xruns, heard as pops); with
  householder 76–78%. So harold costs about 11 points, half of householder. Its two `PinkNoise`
  (hiss) are 19% of harold. Bit-identical savings applied (nulled against the old renders, about
  8%): the screen-only followers at control rate (`Amplitude.kr(A2K.kr(x))`, readings only), the
  cutoff `bw` at control rate (LPF reads it once per block), no dry term when mix is the constant 1
  (the fx units). Don't trade sound for CPU: the user rejected a cheaper householder hiss by ear.
- **Not yet re-tested on hardware:** rachim plus harold with 64 MB, and the harold script on its own.
- Verified offline (`test/run_tests.sh`): the Lua harness, the fx mod harnesses (fork, original, rack),
  the screen and MODS page previews, the engine compile, and 22 NRT renders with `check_renders.py`.
- **Unmeasured:** CPU on the Pi (two `DelayC` lines, about 8 filters per side, `Amplitude` followers:
  should be light), and whether the ranges feel right by ear: FEED's threshold, the VCF's range, the
  compressor's two settings, and M light (deliberately subtle: a few cents).
- Not implemented: the CV jack (time/feed CV) and the effect loop (send after TONE, return before the
  BBD). The user said modulation may come later.

## Files

```
harold.lua               entry: UI, enc/key, polls, animation clock, cleanup
lib/harold_engine.lua    params (specs, formatters, actions → engine), Harold.controls (shared with the
                         fx mod), Harold.ONSET (the measured threshold table), monitor helpers
lib/harold_ui.lua        the tape transport, gauge and toggles: shared by the script and the MODS page
lib/Engine_Harold.sc     Engine_Harold : CroneEngine; *maude (the shared DSP); SynthDef \harold_maude
lib/FxHarold.sc          the fx mod effect (\fxHarold v1 plugin, duck-typed; native \harold rack unit)
lib/mod.lua              the fx mod effect's Lua side: the "fx harold" group (Harold.controls)
lib/mod_menu.lua         SYSTEM > MODS > HAROLD page (live from telemetry)
test/run_tests.sh        offline suite (see Testing)
test/onset.sh            re-measures Harold.ONSET from renders
```

Install on the device: copy the folder to `dust/code/harold/`. **SYSTEM > RESTART** only when a
`.sc` changes.

## Source of truth for the design

Spec sheet: <https://cdn.shopify.com/s/files/1/0234/8231/files/AD-specs.pdf> (`pdftotext -layout`;
page 2 has the block diagram, so render it with `pdftoppm`). Programmer's manual (CV jack DIP
switches): <https://cdn.shopify.com/s/files/1/0234/8231/files/AD-prog.pdf>. The diagram:
IN → buffer → (+) → COMPRESSOR (HI/LO = C) → TONE → [FX loop] → BBD DELAY (TIME, MODULATION = M) → VCF
→ MIX → VOLUME → OUT; FEEDBACK (amount) is taken after the VCF and summed before the compressor; dry
goes straight to MIX. No schematic. Everything below is a behavioural reading, tuned by measurement.

| Manual says                                                                    | Here                                                                                                   |
| ------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------ |
| delay time 50–500 ms                                                            | `time` in ms, exp taper; `.lag(0.25)` so turning it bends the pitch; `DelayC` (max 0.65 s: 128 KB each, see lesson 4) delayed `dt − ControlDur` (LocalIn's block) |
| BBD: dark                                                                       | LPF before and after the line at `bw = (1000/dt).clip(2400, 7000)` Hz; `(x·1.4).tanh/1.4` headroom      |
| JFET feedback compressor first in the wet path; the dry skips it, feedback doesn't | feedback-compressor closed form `gc = 2 / (1 + sqrt(1 + 4·k·e))`, `e = max(env − 0.02, 0)` (soft threshold, linked L/R, attack 5 ms). C light k 2.5 / release 0.15 s / wet makeup 1.6; heavy k 12 / 0.3 s / 2.6. Makeup is on the wet output, **not** in the loop |
| TONE: CW accentuates highs, CCW lows, slight lower-mid dip at noon               | `cos(t·π/2)·LP(350 Hz) + sin(t·π/2)·HP(700 Hz)`, one-pole each: −3 dB flat-ish at noon with a ~3 dB dip around 500 Hz, 0 dB passband at the ends. Wet gets ×1.41 back |
| every repeat goes through TONE; the further from noon, the sooner it feeds back | falls out of the above: noon passes 0.71, the ends 1.0. FEED `g = feed · 2.15`. Measured onsets (test/onset.sh): tone 0 / .25 / .5 / .75 / 1 → feed 0.59 / 0.66 / 0.87 / 0.71 / 0.65 |
| low thundering growl / screeching wail                                         | the runaway pitch follows TONE: ~350 Hz fully CCW, ~1.7 kHz fully CW (check_renders)                   |
| VCF: opens when loud, closes as it quietens; darker every repeat; gates noise   | `LPF` at `400 · 25^k` Hz, `k = (dB(Amplitude(bbd out, 3 ms, 80 ms)) + 60) / 42` clipped 0..1: 400 Hz at −60 dBFS, 10 kHz at −18. In the loop (feedback is after it) |
| M: random offset added to the delay time, jumps up or down unpredictably        | per side: `Lag2(TRand(−1, 1, Dust(1.7 / 2.3 Hz)), 0.12)·0.75 + LFNoise2·0.35`, × relative depth 0 / 0.6% / 2.5% (off / light / heavy) |
| no companding: noisy                                                            | `PinkNoise` after the BBD, before the VCF (gated by it, builds with FEED); `noise` param               |
| MIX, VOLUME ("plenty of output")                                                | equal-power crossfade; volume in dB (−40..+12) applied in SC                                           |
| CV jack, FX loop                                                                | not implemented                                                                                        |
| (extra) stereo                                                                  | two lines. `field` 1 mono (sum in, folded out, no width/cross) / 2 stereo / 3 mono > stereo (option order PSET-stable, append only); `width` (R up to +20% longer); `cross` (feedback cross-feed, 1 = ping-pong) |
| (extra)                                                                         | wet soft ceiling `tanh`; `bypass` (input stops feeding the loop, dry passes) with `trails`; fx sends exactly as householder |

**Engine units = param units** (as wilco): time ms, volume dB, options 1-based. The script, the v1 fx
mod and the rack all send param values unconverted; the rack's param IDs are its default
`fx_harold_<id>`, which v1 uses too.

Polls (Lua reads them at 30 Hz): `mm_rec` (level into the delay, post-compressor), `mm_out` (wet),
`mm_bright` (VCF openness 0..1), `mm_gr` (compressor gain reduction), `mm_wow` (left M offset, relative).
The effect sends the same five as telemetry.

## fx mod effect

Same architecture as wilco (read `../wilco/AGENTS.md` "fx mod effect"): no FxBase subclass,
`\FxSetup.asClass`/`\FxUnit.asClass` lookups only, v1 fork-vs-original slot handling,
`script_post_init` hook `fx harold post init`, rack via `Fx.register` with a native `\harold` unit
(tail 12 s). The group has 12 params (slot, slot dry/wet, the 10 of `Harold.controls`).
`*maude` uses LocalIn/LocalOut: **only once per SynthDef**.

**Live MODS page** (as wilco): `FxHarold.tele` = `SendReply.kr(Impulse.kr(25) · (tele > 0),
'/harold_tele', [rec, out, bright, gr, wow])`; `*relay` forwards to matron as `/fx_harold/tele`. The
page chains `osc.event` while open, turns telemetry on in `init` and off in `deinit`, ticks the shared
UI per reading (rate 25) and redraws. No reading for 0.5 s → the tape stands still. E2 picks SLOT,
TIME, FEED, TONE, MIX, VOLUME, M, C; E3 changes; K3 steps M; K2 back.

## UI

- E1 = TIME (always). E2/E3 = lit pair; K2 cycles FEED·TONE / MIX·VOLUME / M·C; K3 = bypass.
- Values show for 2.5 s after a turn, over a black box between the reels (two rows at most, so the tape
  stays clear): TIME alone if it was turned last, else the lit pair. Bypassed and cold: "bypass".
- Tape transport (`lib/harold_ui.lua`): reels at the top corners; tape at y 33; record head at x 27.
  The tape runs at a fixed `UI.TAPE_PPS` = 48 px/s and the play head slides with TIME (as on an
  Echoplex): `gap = time · 48 px/s` (2.4..24 px; drawn at least 4 px clear of the record head), wobbling
  by `wow·6`. So a blip written now reaches the play head after TIME: the tape between the heads is the
  delay line's content, and the visible tape holds ~1.6 s of history. Each reading writes
  `norm(mm_rec)` (height) with `mm_bright` (dims with the VCF); past the play head it's drawn at 55%.
  Batched by level (≤ 15 fills). The reels have tape packs (`UI:packs`: area-conserving radii 3.5..8.5,
  supply → take-up over a 4-minute spool, then they swap), a flange rim, three spokes, and a bright hub;
  each reel's spin is the tape speed / its pack radius, so the emptier reel spins faster. The tape leaves
  the pack's edge, round guide rollers (x 19, 109), and between them is a 3-px ribbon. The user asked for a slower tape: an earlier version tied the speed to
  TIME (gap on a log scale, 2–4 px per frame), which was too fast.
- FEED gauge under the tape: `Harold.loop = feed / onset(tone)` over 0..1.3, notch at 1; flashes ≥ 1,
  brighter from 0.93 ("edge"). The feed formatter uses the same thresholds (`edge`, `sings`).
- Knob strip (script and MODS page alike): TIME big first (x 8, r 6: it's E1 and the first control),
  then FEED, TONE, MIX, VOLUME (x 25/41/57/73), M and C levers (x 85, 99; C glows with `mm_gr`), LED
  (x 120, off in bypass).
- Rendering: `clock.run` at 30 fps → `ui:tick(state)` + global `redraw()`.
- User-rejected designs: none yet.

## Lessons learned (don't regress these)

1. **The feedback compressor needs a threshold.** Without one, `g = 1/(1 + k·g·e)` cuts even −40 dBFS
   repeats by 5%, so at noon the delay never sang. And write it as `2 / (1 + sqrt(1 + 4ke))`: the
   textbook `(sqrt(1 + 4ke) − 1) / 2ke` is 0/0 at rest, and clipping the denominator made the gain 0,
   which silenced the tail outright.
2. **Compressor makeup goes on the wet, never in the loop**, or the small-signal loop gain rises
   above 1 and FEED no longer sets the threshold.
3. **Random modulation can't be tested by spectrum** in a few seconds (light is a few cents, and each
   render's Dust differs). The check times click echoes instead (`clicks 1` in render.scd).
4. **scsynth's real-time memory is 8 MB on stock norns** (`memSize` is commented out in `Crone.sc`),
   shared by the script's engine and every fx mod. When it runs out, scsynth 3.13 retries the
   failing command every audio cycle: the log floods with `alloc failed`, the server stops answering,
   and the output loops a stale block as noise until a restart. This hit on hardware with rachim
   (two `Fverb2` at 3.1 MB each) plus harold in the rack. Keep every buffer as small as the range
   allows: `DelayC` rounds `maxdelay · SR + 65` up to a power of two, so 0.65 s is 128 KB and 0.75 s
   would be 256 KB. Harold uses about 0.3 MB in all.
5. Everything from the siblings applies: mute the system input monitor from the param action and restore
   it in `cleanup()`; start the pen on a circle (`UI.circle`); never ship a `.sc` stub (the test stub is
   `.sc.stub`); never name an optional class in a `.sc`; no engine commands from `cleanup()`; run render
   loops through bash, not zsh.

## Testing

```bash
FX_RACK=../fx-vehka-v2 test/run_tests.sh [path/to/norns-checkout] [tag]   # defaults: ../norns, v2.9.4
test/onset.sh    # after changing FEED/TONE/compressor/VCF: prints a new Harold.ONSET
```

1. `luac -p`; `harness.lua` against the real paramset: bangs in param units, onset table and formatters,
   E1 TIME, pages and full sweeps, toggles, bypass, 600 clock frames, monitor mute/restore, session
   round-trip with bypass forced off.
2. `mod_harness.lua` (`../fx`, sixolet-style, needs remote `upstream`) and `mod_rack_harness.lua`
   (vehka rack): group of 12, raw values on the wire, the MODS page, telemetry on/off, osc.event chaining.
   `menu_*.png` previews.
3. `frame.lua` + `raster.py`: `play`, `hero`, `short`, `long_heavy`, `sings`, `values`, `toggles`,
   `bypass`. `harold.png` (README) is `hero` at 640×320 for now: replace it with a device screenshot
   when the user takes one, and then don't overwrite it.
4. NRT renders (`render.scd`: a pluck into both inputs at 0.1 s, a left-only pulsed tone from 5 s;
   `clicks 1` swaps in a click every 0.5 s). `check_renders.py`: first repeat at TIME (300 and 60 ms);
   feed 0 is one repeat; growth rises with FEED; noon sings at 0.95 but not 0.8, the extremes sing at
   0.7/0.8; dark runaway low, bright high; peak < 1 at full FEED; repeats darken (centroid); stereo keeps
   sides, cross pings over, mono identical, mono > stereo wide; M wanders echo timing (off 0, light ~0.7 ms,
   heavy ~3.5 ms std); bypass without trails is exactly the dry; heavy C holds the runaway lower.
5. `fx.scd` against both v1 frameworks (nodes/groups per slot, /set, /slot none, telemetry relay);
   `fx_rack.scd`: native unit, telemetry in the def, volume −6 dB halves the RMS (0.50).

Environment: local Lua is 5.5 (harnesses shim `math.pow`); Python deps through `uv run --with`; `ls` is
aliased to eza (use `/bin/ls`). Target stable 260102 / v2.9.4. The noseda skill (`.claude/skills/noseda`)
holds the norns conventions. The project is a git repo (`main`, no remote yet); commit only when asked.
