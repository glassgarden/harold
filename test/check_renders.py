# usage: check_renders.py <dir>: asserts on the NRT renders made by run_tests.sh (see render.scd:
# a pluck into both inputs at 0.1 s, silence, then a pulsed tone into the left input only from 5 s)
import sys, numpy as np, soundfile as sf
D = sys.argv[1]
fails = 0

def load(n):
    x, sr = sf.read(f'{D}/{n}.wav')
    assert not np.isnan(x).any(), n + ': NaN'
    return x, sr

def rms(n, t0, t1, ch=None):
    x, sr = load(n)
    s = x[int(t0 * sr):int(t1 * sr)]
    r = np.sqrt((s ** 2).mean(0))
    return r if ch is None else r[ch]

def db(v): return 20 * np.log10(v + 1e-12)

def growth(n):
    """dB change of the right channel (the pluck's repeats only) from 1.5-2.5 s to 4-5 s:
    negative = the repeats die away, positive = the delay sings"""
    return db(rms(n, 4, 5, 1)) - db(rms(n, 1.5, 2.5, 1))

def centroid(n, t0, t1, ch=1):
    x, sr = load(n)
    a = x[int(t0 * sr):int(t1 * sr), ch]
    s = np.abs(np.fft.rfft(a * np.hanning(len(a)))); f = np.fft.rfftfreq(len(a), 1 / sr)
    return float((s * f).sum() / (s.sum() + 1e-12))

def onset_time(n):
    """seconds from the pluck to the first repeat (right channel, wet only)"""
    x, sr = load(n)
    a = np.abs(x[int(0.15 * sr):int(0.8 * sr), 1])
    return 0.15 + np.argmax(a > 0.3 * a.max()) / sr - 0.1

def check(what, ok):
    global fails
    print(('OK   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1

t = onset_time('t300')
check(f"the first repeat comes TIME after the note: {t * 1000:.0f} ms (time 300)", abs(t - 0.3) < 0.02)
t = onset_time('t60')
check(f"short delays too: {t * 1000:.0f} ms (time 60)", abs(t - 0.06) < 0.015)
g = {n: growth(n) for n in ('f0', 'f45', 'f75', 'f95', 'dark70', 'bright80', 'mid80')}
check(f"feed 0 is a single repeat (tail {db(rms('f0', 1.5, 5, 1)):.0f} dB)", rms('f0', 1.5, 5, 1) < 1e-4)
check(f"repeats grow with feed: {g['f45']:.1f} < {g['f75']:.1f} dB", g['f45'] < g['f75'] < 0)
check(f"feed 0.95 at noon sings: {g['f95']:+.1f} dB", g['f95'] > 0)
check(f"tone off noon brings feedback sooner: dark 0.7 {g['dark70']:+.1f}, bright 0.8 {g['bright80']:+.1f}, "
      f"noon 0.8 {g['mid80']:+.1f} dB", g['dark70'] > 0 and g['bright80'] > 0 and g['mid80'] < 0)
lo, hi = centroid('dark100', 8.5, 10), centroid('bright100', 8.5, 10)
check(f"dark sings low ({lo:.0f} Hz), bright sings high ({hi:.0f} Hz)", lo < 600 and hi > 1000)
x, _ = load('f100')
check(f"full feed stays under full scale (peak {np.abs(x).max():.2f})", np.abs(x).max() < 1.0)
c1, c2 = centroid('f45', 0.3, 1.3), centroid('f45', 2, 3)
check(f"every repeat darker (VCF): centroid {c1:.0f} -> {c2:.0f} Hz", c2 < 0.8 * c1)
r = rms('f45', 5.2, 8)
check(f"stereo keeps sides: a left-only tone stays left (L/R rms {r.round(4)})", r[1] < 0.02 * r[0])
r = rms('cross', 5.2, 8)
check(f"cross feed pings it over (L/R rms {r.round(4)})", r[1] > 0.3 * r[0])
x, sr = load('mono'); s = x[int(5.2 * sr):int(8 * sr)]
check(f"mono field: identical sides (corr {np.corrcoef(s[:, 0], s[:, 1])[0, 1]:.3f})", np.corrcoef(s[:, 0], s[:, 1])[0, 1] > 0.999)
x, sr = load('mw'); s = x[int(5.2 * sr):int(8 * sr)]
c = np.corrcoef(s[:, 0], s[:, 1])[0, 1]; r = np.sqrt((s ** 2).mean(0))
check(f"mono > stereo: both sides, not identical (corr {c:.3f}, rms {r.round(3)})", c < 0.99 and abs(np.log(r[0] / r[1])) < 0.5)
# M moves the delay time: a click every 0.5 s, feed 0; how much each echo's arrival wanders (ms)
def jitter(n):
    x, sr = load(n)
    a = np.abs(x[:, 1])
    t = []
    for k in range(1, 19):                     # the clicks at 0.1 + k/2 s, their echoes ~300 ms later
        lo, hi = int((0.1 + k / 2 + 0.2) * sr), int((0.1 + k / 2 + 0.45) * sr)
        t.append((lo + np.argmax(a[lo:hi])) / sr - (0.1 + k / 2))
    return np.std(t) * 1000
j0, j1, j2 = jitter('c_off'), jitter('c_light'), jitter('c_heavy')
check(f"M wanders the delay time: echo timing std {j0:.2f} (off) < {j1:.2f} (light) < {j2:.2f} ms (heavy)",
      j0 < 0.1 and j0 < j1 < j2 and j2 > 1)
by = rms('byp', 8.5, 10)
dry = rms('dry', 8.5, 10)
check(f"bypass with trails off is the dry (rms {by.round(4)} vs {dry.round(4)})", np.abs(by - dry).max() < 0.002 and by[1] < 1e-4)
# the compressor holds a runaway at a steady level: heavy holds it lower (before its larger makeup)
lt, hv = rms('f100', 8.5, 10, 1) / 1.6, rms('f100h', 8.5, 10, 1) / 2.6
check(f"C heavy holds the singing lower: {db(lt):.1f} (light) / {db(hv):.1f} dB (heavy), before makeup", hv < 0.8 * lt)
print('RENDER CHECKS ' + ('PASSED' if fails == 0 else f'FAILED: {fails}'))
sys.exit(1 if fails else 0)
