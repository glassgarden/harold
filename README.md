# harold

A dark analogue delay for norns. Every repeat goes back through a compressor, a tone stage, a bucket brigade delay line and a filter that closes as the sound fades. So each echo comes back a little darker than the last, and the loop can run away into a low growl or a high wail. A random wobble on the delay time makes it feel like tape.

![harold display](harold.png)

It's an homage to the signal flow of the Fairfield Circuitry _Meet Maude_ (an analogue BBD delay), rebuilt in SuperCollider. It is not a circuit model, and it has no affiliation with Fairfield. Unlike the pedal it's stereo: there's one delay per side, and the two can be cross-fed.

```txt
in ─┬────────────────────────────────────────────────────────── dry ─┐
    └─(+)─ COMPRESSOR ─ TONE ─ BBD DELAY ─ VCF ─┬─────────── wet ─ MIX ─ VOLUME ─ out
       ↑    (C light/heavy)    (TIME, M wobble) │
       └──────────────── FEED ◄─────────────────┘
```

## Install

On maiden, run:

```sh
;install https://github.com/glassgarden/harold
```

or copy the repository to your `dust/code` folder.

1. Run **SYSTEM > RESTART** once, so SuperCollider compiles `lib/Engine_Harold.sc`.
2. Select `harold` from the script list.

harold mutes the system **monitor** level while it runs, because the engine supplies the dry signal itself (for MIX and bypass). Your previous monitor level comes back when you leave the script.

## Controls

|         |                                                       |
| ------- | ----------------------------------------------------- |
| E1      | TIME                                                  |
| E2 / E3 | the lit pair                                          |
| K2      | next pair: FEED·TONE → MIX·VOLUME → the M·C toggles   |
| K3      | bypass                                                |

## The screen

A tape transport. There's no tape in the pedal, but this is the picture its sound asks for.

- **Heads:** the tape runs left to right at a steady speed past a record head and a play head. The play head slides with TIME, as on an Echoplex: a short delay puts the heads close together.
- **The tape:** what's written on it is what's in the delay line right now. Each echo passes under the play head as you hear it, so a trail of repeats is a row of blips that get smaller and dimmer. They dim because the filter closes as they fade. Past the play head, the tape shows what you've already heard. When the delay sings, the tape fills up solid.
- **Reels:** the tape winds off the left reel onto the right one, so the packs shrink and grow as you play, and the emptier reel spins faster.
- **Wobble:** with M on, the play head wanders and the reels speed up and slow down.
- **The gauge** under the tape is FEED against the point where the loop starts to sing (the notch). TONE moves the notch, because the further TONE is from noon, the sooner the delay runs away. Past the notch the gauge flashes.
- **Knob strip:** the big TIME knob first, then FEED, TONE, MIX, VOLUME, the M and C toggles and the LED (off in bypass). The lit pair is underlined. The C lever glows while the compressor is working.

## Params

**HAROLD**: these mirror the panel.

- **time:** 50 to 500 ms. Turning it bends the pitch of the repeats, as on an analogue delay.
- **feed:** how much of the output goes back in. It reads _edge_ near the threshold and _sings_ past it. At noon TONE, that's about 87%; with TONE fully counter-clockwise it's about 59%, and fully clockwise about 65%. The compressor holds a runaway at a steady level instead of letting it blow up, so you can sit on the threshold and play it.
- **tone:** counter-clockwise is _dark_: lows only, and the runaway is a low growl. Clockwise is _bright_: highs only, and the runaway is a high wail. At noon there's a slight dip in the lower mids. Every repeat goes through it, so it shapes the colour of the trail and where it runs away.
- **mix:** dry ↔ wet, as an equal-power crossfade.
- **volume:** output level; 0 dB is unity, with up to +12 dB more.
- **modulation (M):** a random offset on the delay time that jumps up or down now and then and glides there, like a reel-to-reel motor that isn't quite steady. _0 off_, _1 light_ (a few cents) or _2 heavy_ (seasick).
- **compression (C):** the compressor ahead of the delay. _0 light_ or _1 heavy_. The dry signal doesn't go through it; every repeat does. Heavy evens the repeats out more, and holds a runaway lower.

**INSIDE**: the trims you'd find inside the box, and the stereo parts.

- **bbd noise:** hiss inside the delay line. The filter gates it: you hear it as a breath after loud playing, and it builds up with FEED.
- **field:** how the two inputs and outputs are used.
  - _mono_: sums L+R and gives the same result on both outputs, like the pedal.
  - _stereo_ (default): L goes into the left delay and R into the right.
  - _mono > stereo_: sums L+R into both delays, for a wide delay from one guitar in either jack.
- **width:** how much longer the right delay is than the left (up to 20%). Each side also wobbles on its own.
- **cross feed:** how much of each side's repeats goes to the other side. At 100% it ping-pongs.
- **bypass trails:** _on_ (default): in bypass the input stops feeding the delay and the repeats ring out. _off_: the wet is muted with the bypass.
- **dry monitor:** _muted_ (default) or _system level_. The norns input monitor sends dry input straight to the outputs, beside the engine, so with it up even 100% wet still sounds dry. harold mutes it while running and restores your MIX setting on exit.
- **bypass**

**FX SENDS**: these appear only when the [fx mod](https://splines.cc/guides/fx/) is installed and enabled.

- **send a** / **send b:** how much of harold's output goes to the effects in the fx mod's _send a_ and _send b_ slots. The sends take the final output, after VOLUME.

Your settings are saved when you leave the script (or put norns to sleep) and restored the next time you load it. Bypass always starts off. This session file is separate from your presets: save and load PSETs from PARAMS as usual. Every param can be MIDI-mapped with PMAP.

## As an effect in other scripts

harold is also an effect for the [fx mod](https://splines.cc/guides/fx/), so you can put the delay on any script that uses a SuperCollider engine (or nb voices).

1. Install the fx mod in `dust/code/fx`: sixolet's original, the sonocircuit fork, or vehka's rack (`v2` branch). On the rack, harold is a native unit: place it from the rack page or its **slot**, as with any other effect.
2. In **SYSTEM > MODS**, enable **fx** and **harold**, then **SYSTEM > RESTART**.
3. Load any script. In PARAMS, open the **fx harold** group and set **slot**:
   - **insert**: processes the script's whole output. **dry/wet** appears and works like MIX.
   - **send a** / **send b**: processes only what the script sends to that bus. The return is added to the dry sound, so it's a classic delay send.

For quick access, open **SYSTEM > MODS > HAROLD** (K3 on the mod's name) while a script runs. It shows the same tape transport, live. **E2** picks a control (SLOT, TIME, FEED, TONE, MIX, VOLUME, M, C), **E3** changes it, **K3** steps M, and **K2** goes back. It edits the same params as the PARAMS group, so PSETs and MIDI mapping still work.

The group has everything but MIX and bypass: the slot's dry/wet and _none_ do those jobs.

The effect's settings are saved in the host script's PSETs. They aren't restored when a script starts: each script load starts with the defaults and the slot at _none_.

Without the fx mod, nothing changes: the harold script works as before and the mod stays off.

**If the sound turns to a loud buzz** after you add an effect, restart norns (SYSTEM > RESTART). SuperCollider on norns has 8 MB of real-time memory, shared by the script's engine and every effect, and it locks up when that runs out. Some engines use most of it on their own: rachim's two reverbs take about 6 MB. harold needs about 0.3 MB, but that can still be the last straw. To rule it out, raise the limit in `~/norns/sc/core/Crone.sc`: uncomment `server.options.memSize = 2**16;` (64 MB) and restart. A norns update undoes this change, so apply it again after each update.

## Credits

The signal flow follows Fairfield Circuitry's published block diagram and manual for the _Meet Maude_. The CV jack and effect loop aren't here: norns has no CV input, and modulation can come later. This script is an independent reimplementation.
