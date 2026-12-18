// Engine_Harold
// a dark analogue (BBD) delay, after the signal flow of a compressor-in-the-loop BBD delay pedal,
// doubled for stereo (one delay per side, optionally cross-fed). One side:
//
//   in -+---------------------------------------------------------------- dry ---+
//       |                                                                         |
//       +-> (+) -> COMPRESSOR -> TONE -> BBD DELAY -> VCF -+-> wet ------------> MIX -> VOLUME -> out
//            ^      (C light/heavy)       (TIME, M mod)    |
//            +---------------- FEED <----------------------+
//
// The dry signal skips the compressor; every repeat goes through it, the tone stage, the BBD and
// the envelope-controlled low pass (VCF), which closes as the level falls, so each repeat comes
// back a little darker. The tone stage is a low pass / high pass crossfade (a dip in the lower
// mids at noon); since it's in the loop, the further it's turned from noon the more gain one end
// of the spectrum gets, and the sooner the delay runs away (a low growl CCW, a wail CW). The
// compressor keeps the runaway at a steady level instead of letting it blow up.
//
// commands (engine units = the Lua param units, so the script, the v1 fx mod and the rack all send
// param values as they are; all smoothed in the synth):
//   time f      delay time in ms (50..500)
//   feed f      0..1: feedback amount (self-oscillation from about 0.6..0.85, depending on TONE)
//   tone f      0..1: 0 dark (low pass), 0.5 a slight lower-mid dip, 1 bright (high pass)
//   mix f       0 = dry, 1 = wet; equal-power crossfade
//   volume f    output level in dB (-40..+12)
//   mod i       random delay time modulation (the M switch): 1 off, 2 light, 3 heavy
//   comp i      compressor (the C switch): 1 light, 2 heavy
//   noise f     BBD hiss 0..1 (inside the loop, gated by the VCF)
//   field i     1 = mono (L+R in, mono out, like the pedal), 2 = stereo (L/R kept),
//               3 = mono > stereo (L+R into both delays, stereo out)
//   width f     0..1: how much longer the right delay is (up to 20%), plus its own modulation
//   cross f     0..1: feedback cross-feed between the sides (1 = ping-pong)
//   bypass i    0/1: the input stops feeding the delay, the dry passes
//   trails i    0/1: 1 = repeats ring out in bypass, 0 = the wet is muted too
//
//   send_a f    level 0..1 to the fx mod's ~sendA bus (post-volume, includes bypass)
//   send_b f    level 0..1 to the fx mod's ~sendB bus
//
// polls (Lua reads them at 30 Hz):
//   mm_rec      level written into the delay (after the compressor), mean of L/R
//   mm_out      wet output level, mean of L/R
//   mm_bright   how open the VCF is, 0..1 (mean of L/R)
//   mm_gr       compressor gain reduction, 0 (none) .. 1
//   mm_wow      the left delay's current modulation offset, relative (e.g. 0.01 = 1% longer)

Engine_Harold : CroneEngine {
	var synth;
	var buses;
	var sinkBus; // owned fallback for the sends when the fx mod isn't there

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	// The whole pedal, shared by this engine and the fx mod effect (FxHarold). Makes its own named
	// controls (time, feed, tone, volume, mod, comp, noise, field, width, cross); the caller gives
	// the raw inputs plus mix, bypass and the trails switch, already smoothed (or constants).
	// Returns (out: stereo array, rec, outLvl, bright, gr, wow: control-rate readings).
	// Uses LocalIn/LocalOut: only once per SynthDef.
	*maude { arg rawL, rawR, mix = 1, bypass = 0, trails = 1;
		var time = \time.kr(350), feed = \feed.kr(0.45), tone = \tone.kr(0.5);
		var volume = \volume.kr(0), mod = \mod.kr(2), comp = \comp.kr(1);
		var noise = \noise.kr(0.2), field = \field.kr(2), width = \width.kr(0.25), cross = \cross.kr(0);

		// field: 1 mono (sum in, mono out), 2 stereo, 3 mono > stereo. Lagged weights: no clicks
		var sep = BinaryOpUGen('==', field.round, 2).lag(0.05);   // inputs kept apart
		var mono = BinaryOpUGen('==', field.round, 1).lag(0.05);  // output folded to mono
		var sum = rawL + rawR;
		var dry = [(sum * (1 - sep)) + (rawL * sep), (sum * (1 - sep)) + (rawR * sep)];
		var feeds = dry * (1 - bypass);

		// FEED: small-signal loop gain. The tone stage passes 0.71 at noon and 1.0 at either end,
		// so the delay starts to sing at about 0.87 at noon, 0.6 fully CCW and 0.65 fully CW (measured by
		// test/onset.sh; lib/harold_engine.lua keeps the table, Harold.ONSET, for the screen)
		var g = feed.lag(0.05).clip(0, 1) * 2.15;

		// TIME: the BBD clock follows the knob with a little slew, so turning it bends the pitch
		var dt = time.clip(50, 500).lag(0.25) * 0.001;
		var dts = [dt, dt * (1 + (width.lag(0.2).clip(0, 1) * 0.2 * (1 - mono)))];

		// M: a random offset added to the delay time, jumping up or down now and then and
		// gliding there (a reel-to-reel motor not quite steady), plus a slow drift. Each side its own
		var depth = Select.kr(mod.round.clip(1, 3) - 1, [0, 0.006, 0.025]).lag(0.2);
		var wows = [1.7, 2.3].collect { arg rate, i;
			var jump = Lag2.kr(TRand.kr(-1, 1, Dust.kr(rate)), 0.12);
			((jump * 0.75) + (LFNoise2.kr(0.37 + (i * 0.11)) * 0.35)) * depth
		};

		// C: a JFET-style feedback compressor ahead of the delay (the repeats go through it, the dry
		// doesn't). For a feedback compressor g = 1 / (1 + k * g * env) => solved for g. Linked L/R
		var k = Select.kr(comp.round.clip(1, 2) - 1, [2.5, 12]).lag(0.1);
		var release = Select.kr(comp.round.clip(1, 2) - 1, [0.15, 0.3]);
		var makeup = Select.kr(comp.round.clip(1, 2) - 1, [1.6, 2.6]).lag(0.1);

		// TONE: low pass (350 Hz) and high pass (700 Hz) crossfaded at equal power. Flat-ish at the
		// ends of each band, a dip of about 3 dB around 500 Hz at noon
		var t = tone.lag(0.05).clip(0, 1);
		var lpC = exp(-2pi * 350 * SampleDur.ir), hpC = exp(-2pi * 700 * SampleDur.ir);
		var toneStage = { arg x;
			(OnePole.ar(x, lpC) * (t * 0.5pi).cos) + ((x - OnePole.ar(x, hpC)) * (t * 0.5pi).sin)
		};
		var hiss = noise.lag(0.1).clip(0, 1).squared * 0.004;

		var fb = LocalIn.ar(2);
		var c = cross.lag(0.1).clip(0, 1) * (1 - mono);
		var xs = [(fb[0] * (1 - c)) + (fb[1] * c), (fb[1] * (1 - c)) + (fb[0] * c)];
		var env, gc, comped, ys, opens, wet, dryGain, wetGain, final;

		// the loop input: the dry feed plus the repeats, with the coupling caps' low cut
		xs = 2.collect { arg i; HPF.ar(feeds[i] + (g * xs[i]), 35) };
		// a soft threshold (about -34 dBFS), so quiet repeats pass at unity: the FEED knob alone
		// sets the small-signal loop gain
		env = max(Amplitude.kr(xs[0], 0.005, release), Amplitude.kr(xs[1], 0.005, release));
		env = (env - 0.02).max(0);
		gc = 2 / (1 + (1 + (4 * k * env)).sqrt); // = (sqrt(1 + 4ke) - 1) / 2ke, 1 at rest
		comped = xs * gc;

		opens = Array.newClear(2);
		ys = 2.collect { arg i;
			var d = Lag.ar(K2A.ar(dts[i] * (1 + wows[i])), 0.01);
			// a BBD's bandwidth follows its clock: the longer the delay, the darker
			// (LPF reads its cutoff once per block, so a control-rate cutoff is the same sound, cheaper)
			var bw = (1000 / A2K.kr(d)).clip(2400, 7000);
			var y = toneStage.(comped[i]);
			y = (y * 1.4).tanh / 1.4; // BBD headroom
			y = LPF.ar(y, bw);
			// one control block of the loop is LocalIn's: take it off so the repeat time is TIME
			// max 0.65 s: the longest is 0.5 · 1.2 (width) · 1.0275 (heavy M) = 0.617 s, and 0.65 s
			// fits a 32768-sample buffer (128 KB). Stock norns gives scsynth 8 MB of RT memory,
			// shared with the script's engine: don't round up to 65536.
			y = DelayC.ar(y, 0.65, (d - ControlDur.ir).max(0));
			y = LPF.ar(y, bw) + PinkNoise.ar(hiss);
			// VCF: opens with the level of what comes out of the delay, closes as it fades
			opens[i] = ((Amplitude.kr(y, 0.003, 0.08).max(1e-5).ampdb + 60) / 42).clip(0, 1);
			y = LPF.ar(y, (400 * (25 ** opens[i])).lag(0.01));
			LeakDC.ar(y)
		};
		LocalOut.ar(ys);

		// the wet: back up from the tone dip and the compressor, folded for mono, a soft ceiling
		wet = ys * makeup * 1.41;
		wet = (wet * (1 - (mono * 0.5))) + (wet.reverse * (mono * 0.5));
		wet = wet.tanh;

		// fully wet, no bypass (the rack's unit): the dry term is dry * cos(pi/2) = dry * 6e-17
		if((mix == 1) and: { bypass == 0 }) {
			final = wet;
		} {
			dryGain = (mix * 0.5pi).cos;
			wetGain = (mix * 0.5pi).sin;
			final = (dry * (dryGain + ((1 - dryGain) * bypass)))
				+ (wet * wetGain * (1 - (bypass * (1 - trails))));
		};
		final = final * volume.clip(-60, 24).lag(0.05).dbamp;
		// the readings only drive the screen: their followers run at control rate (one sample per
		// block, cheaper on the Pi), on the block's first sample. The audio doesn't use them
		^(
			out: final,
			rec: Amplitude.kr(A2K.kr((comped[0] + comped[1]) * 0.5), 0.01, 0.1),
			outLvl: Amplitude.kr(A2K.kr((wet[0] + wet[1]) * 0.5), 0.01, 0.15),
			bright: (opens[0] + opens[1]) * 0.5,
			gr: 1 - gc,
			wow: wows[0]
		)
	}

	*synthDef {
		^SynthDef(\harold_maude, {
			arg inL = 0, inR = 1, out = 0, busTele = 0,
			mix = 0.4, bypass = 0, trails = 1,
			sendABus = 0, sendBBus = 0, sendA = 0, sendB = 0;
			var r = this.maude(In.ar(inL), In.ar(inR), mix.lag(0.05), bypass.lag(0.02), trails.lag(0.02));
			Out.kr(busTele, [r[\rec], r[\outLvl], r[\bright], r[\gr], r[\wow]]);
			Out.ar(out, r[\out]);
			// the final output also feeds the fx mod sends (post-volume, like a pedal into the next one)
			Out.ar(sendABus, r[\out] * sendA.lag(0.05));
			Out.ar(sendBBus, r[\out] * sendB.lag(0.05));
		});
	}

	alloc {
		var sendBusA, sendBusB;
		buses = Bus.control(context.server, 5);
		// fx mod's global stereo send buses (sixolet/fx makes them at startup, the
		// sonocircuit fork at script_pre_init, before engine load)
		sendBusA = ~sendA;
		sendBusB = ~sendB;
		if(sendBusA.isNil or: { sendBusB.isNil }) {
			sinkBus = Bus.audio(context.server, 2);
			sendBusA = sendBusA ? sinkBus;
			sendBusB = sendBusB ? sinkBus;
			"Engine_Harold: fx mod send buses not found; sends are silent".postln;
		};
		this.class.synthDef.send(context.server);
		context.server.sync;

		synth = Synth.new(\harold_maude, [
			\inL, context.in_b[0].index,
			\inR, context.in_b[1].index,
			\out, context.out_b.index,
			\busTele, buses.index,
			\sendABus, sendBusA.index,
			\sendBBus, sendBusB.index
		], context.xg);

		[
			[\time, 50, 500], [\feed, 0, 1], [\tone, 0, 1], [\mix, 0, 1], [\volume, -60, 24],
			[\noise, 0, 1], [\width, 0, 1], [\cross, 0, 1]
		].do { arg spec;
			var name = spec[0], lo = spec[1], hi = spec[2];
			this.addCommand(name, "f", { arg msg; synth.set(name, msg[1].clip(lo, hi)) });
		};
		[[\mod, 1, 3], [\comp, 1, 2], [\field, 1, 3], [\bypass, 0, 1], [\trails, 0, 1]].do { arg spec;
			var name = spec[0], lo = spec[1], hi = spec[2];
			this.addCommand(name, "i", { arg msg; synth.set(name, msg[1].clip(lo, hi)) });
		};
		this.addCommand(\send_a, "f", { arg msg; synth.set(\sendA, msg[1].clip(0, 1)) });
		this.addCommand(\send_b, "f", { arg msg; synth.set(\sendB, msg[1].clip(0, 1)) });

		[\mm_rec, \mm_out, \mm_bright, \mm_gr, \mm_wow].do { arg name, i;
			var bus = buses.subBus(i);
			this.addPoll(name, { bus.getSynchronous });
		};
	}

	free {
		if(synth.notNil) { synth.free; synth = nil };
		if(buses.notNil) { buses.free; buses = nil };
		if(sinkBus.notNil) { sinkBus.free; sinkBus = nil };
	}
}
