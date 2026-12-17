# usage: analyze.py file.wav -> NaN/peak, the tail's RMS envelope (dB, 250 ms windows, 0-5 s),
# the spectral centroid of the first few repeats vs later ones (darker every repeat?), L/R stats
import sys, numpy as np, soundfile as sf
x, sr = sf.read(sys.argv[1])
print('nan', bool(np.isnan(x).any()), 'peak', round(float(np.abs(x).max()), 3))
m = x.mean(1)
w = int(0.25 * sr)
env = [20 * np.log10(np.sqrt((m[i:i + w] ** 2).mean()) + 1e-9) for i in range(0, 5 * sr - w + 1, w)]
print('tail dB', ' '.join(f'{v:.0f}' for v in env))
def centroid(a):
    s = np.abs(np.fft.rfft(a * np.hanning(len(a)))); f = np.fft.rfftfreq(len(a), 1 / sr)
    return float((s * f).sum() / (s.sum() + 1e-12))
print('centroid 0.3-1.3 s', round(centroid(m[int(0.3 * sr):int(1.3 * sr)])), 'Hz; 2-3 s', round(centroid(m[int(2 * sr):int(3 * sr)])), 'Hz')
s = x[int(5.2 * sr):int(8 * sr)]
print('tone rms L/R', np.sqrt((s ** 2).mean(0)).round(3), 'LRcorr', np.corrcoef(s[:, 0], s[:, 1])[0, 1].round(3))
s = x[int(8.5 * sr):int(10 * sr)]
print('8.5-10 s rms L/R', np.sqrt((s ** 2).mean(0)).round(4))
