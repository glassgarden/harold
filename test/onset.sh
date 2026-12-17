#!/usr/bin/env bash
# Measures where the delay starts to sing for each TONE (the table Harold.ONSET in
# lib/harold_engine.lua, which the screen's FEED gauge and the "edge"/"sings" labels use).
# Re-run it after changing FEED, TONE, the compressor or the VCF in Engine_Harold.sc.
# usage: test/onset.sh            needs sclang and uv
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(dirname "$HERE")"
OUT="$(mktemp -d -t harold-onset-XXXX)"
mkdir -p "$OUT/stub"
cp "$HERE/CroneEngineStub.sc.stub" "$OUT/stub/CroneEngineStub.sc"
printf 'includePaths:\n  - %s/stub\n  - %s/lib\nexcludePaths: []\npostInlineWarnings: false\n' "$OUT" "$PROJ" > "$OUT/lang.yaml"
FEEDS="0.5 0.55 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1"
for t in 0 0.25 0.5 0.75 1; do
  for f in $FEEDS; do
    (cd "$OUT" && timeout 120 sclang -l "$OUT/lang.yaml" "$HERE/render.scd" "$OUT" "o_${f}_$t.wav" feed "$f" tone "$t" mod 1 > /dev/null 2>&1)
  done
done
uv run -q --no-project --with numpy --with soundfile python -I -W ignore - "$OUT" "$FEEDS" <<'PY'
import sys, numpy as np, soundfile as sf
D, feeds = sys.argv[1], sys.argv[2].split()
onsets = []
for t in ['0', '0.25', '0.5', '0.75', '1']:
    g = []
    for f in feeds:
        x, sr = sf.read(f'{D}/o_{f}_{t}.wav'); m = x[:5 * sr, 1]  # right: the pluck's repeats only
        a = np.sqrt((m[int(1.5 * sr):int(2.5 * sr)] ** 2).mean()); b = np.sqrt((m[4 * sr:5 * sr] ** 2).mean())
        g.append(20 * np.log10((b + 1e-9) / (a + 1e-9)))
    # where the growth over 2.5 s crosses 0 dB, interpolated
    fs = [float(f) for f in feeds]
    on = next((fs[i - 1] + (fs[i] - fs[i - 1]) * -g[i - 1] / (g[i] - g[i - 1])
               for i in range(1, len(g)) if g[i - 1] < 0 <= g[i]), None)
    onsets.append(on)
    print(f'tone {t:>4}: growth dB', ' '.join(f'{v:6.1f}' for v in g), ' onset', None if on is None else round(on, 2))
print('Harold.ONSET = {', ', '.join('nil' if o is None else f'{o:.2f}' for o in onsets), '}')
PY
