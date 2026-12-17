// usage: sclang -l lang.yaml render.scd <outdir> <out-name> [key value ...]
// NRT-renders \harold_maude, full wet, on a plucked 220 Hz saw (a guitar stand-in) into both
// inputs at 0.1 s, then silence (the repeats' tail), then a pulsed 440 Hz tone in the left input
// only from 5 s. key/value pairs set the synth controls at the start; "bypassAt8" 1 bypasses at 8 s.
// "clicks" 1 replaces the source with a click every 0.5 s into both inputs (for timing the repeats).
var dir = thisProcess.argv[0];
var name = thisProcess.argv[1] ? "out.wav";
var pairs = thisProcess.argv.drop(2).clump(2).collect { |kv| [kv[0].asSymbol, kv[1].asFloat] };
var ctl = pairs.reject { |kv| [\bypassAt8, \clicks].includes(kv[0]) }.flatten;
var clicks = pairs.detect { |kv| kv[0] == \clicks } !? { |kv| kv[1] } ? 0;
var bypassAt8 = pairs.detect { |kv| kv[0] == \bypassAt8 };
var def = Engine_Harold.synthDef;
var src = SynthDef(\src, { arg out = 4, clicks = 0;
	var pluck = LPF.ar(Saw.ar(220), 3000) * EnvGen.ar(Env.perc(0.002, 0.25), Impulse.ar(0)) * 0.4;
	var env = Decay2.ar(Impulse.ar(1.0) * (Sweep.ar > 4.9), 0.01, 0.3);
	var tone = SinOsc.ar(440) * env * 0.3;
	var click = Impulse.ar(2) * 0.5;
	Out.ar(out, Select.ar(clicks, [[pluck + tone, pluck], [click, click]]));
});
var score, opts, events;
def.writeDefFile(dir); src.writeDefFile(dir);
events = [
	[0.0, ['/d_load', dir +/+ "harold_maude.scsyndef"]],
	[0.0, ['/d_load', dir +/+ "src.scsyndef"]],
	[0.01, ['/s_new', \harold_maude, 1001, 0, 0, \inL, 4, \inR, 5, \out, 0, \busTele, 0, \mix, 1] ++ ctl],
	[0.1, ['/s_new', \src, 1000, 2, 1001, \out, 4, \clicks, clicks]]
];
if(bypassAt8.notNil and: { bypassAt8[1] > 0 }) { events = events.add([8.0, ['/n_set', 1001, \bypass, 1]]) };
events = events.add([10.0, ['/c_get', 0]]);
score = Score(events);
opts = ServerOptions.new.numOutputBusChannels_(2).numInputBusChannels_(2).sampleRate_(48000);
score.recordNRT(dir +/+ name ++ ".osc", dir +/+ name, nil, 48000, "WAV", "float", opts, "", 10,
	{ "RENDER DONE".postln; 0.exit });
