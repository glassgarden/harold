#!/usr/bin/env bash
# Offline checks for harold (no norns needed).
# usage: test/run_tests.sh [path/to/norns-checkout] [tag]   (default checkout: ../norns, then ../../norns)
# env: FX_CHECKOUT (sixolet/fx-style checkout, default ../fx), FX_RACK (vehka/fx v2 checkout, optional)
# needs: lua + luac (5.3+), git; optional: sclang/scsynth, uv (for numpy/soundfile/pillow)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(dirname "$HERE")"
if [ -n "${1:-}" ]; then NORNS="$1"
elif [ -d "$PROJ/../norns" ]; then NORNS="$PROJ/../norns"
else NORNS="$PROJ/../../norns"; fi
TAG="${2:-v2.9.4}"
OUT="$(mktemp -d -t harold-test-XXXX)"
PY="uv run -q --no-project --with numpy --with soundfile python -I -W ignore"
echo "== output: $OUT"

echo "== lua syntax"
luac -p "$PROJ/harold.lua" "$PROJ"/lib/*.lua

echo "== norns core $TAG"
mkdir -p "$OUT/core"
git -C "$NORNS" archive "$TAG" lua | tar -x -C "$OUT/core"

echo "== lua harness (params, actions, enc/key, pages, animation clock, session, monitor)"
status=0
lua "$HERE/harness.lua" "$OUT/core" "$PROJ" "$OUT/data/" > "$OUT/harness.log" 2>&1 || status=$?
grep -v "clobber\|maintainer\|collision\|^!!!\|^pset >>" "$OUT/harness.log" || true
[ "$status" = 0 ] || { echo "lua harness failed"; exit 1; }

FX="$(cd "${FX_CHECKOUT:-$PROJ/../fx}" 2>/dev/null && pwd || true)"
if [ -n "$FX" ] && [ -f "$FX/lib/fx.lua" ]; then
  echo "== fx mod effect: lib/mod.lua against $FX/lib/fx.lua"
  lua "$HERE/mod_harness.lua" "$OUT/core" "$PROJ" "$FX" "$OUT"
  if command -v uv >/dev/null; then
    uv run -q --no-project --with pillow python -I "$HERE/raster.py" "$OUT" menu_nofx menu_noscript menu_slot menu_feed menu_mix menu_live menu_sings menu_off
    echo "   $OUT/{menu_nofx,menu_noscript,menu_slot,menu_feed,menu_mix,menu_live,menu_sings,menu_off}.png"
  fi
else
  echo "== fx mod effect: no fx checkout at ${FX_CHECKOUT:-$PROJ/../fx} (set FX_CHECKOUT), skipped"
fi

# vehka/fx (the rack, v2 branch): set FX_RACK to a checkout of it
FX_RACK="$(cd "${FX_RACK:-/nonexistent}" 2>/dev/null && pwd || true)"
if [ -n "$FX_RACK" ] && [ -f "$FX_RACK/lib/core.lua" ]; then
  echo "== fx rack (vehka/fx): lib/mod.lua against $FX_RACK/lib/core.lua"
  lua "$HERE/mod_rack_harness.lua" "$OUT/core" "$PROJ" "$FX_RACK"
fi

if command -v uv >/dev/null; then
  echo "== screen preview"
  lua "$HERE/frame.lua" "$OUT/core" "$PROJ" "$OUT" 2>&1 | grep -v "^pset >>" || true
  uv run -q --no-project --with pillow python -I "$HERE/raster.py" "$OUT" play hero short long_heavy sings values toggles bypass
  echo "   $OUT/{play,hero,short,long_heavy,sings,values,toggles,bypass}.png"
fi

if command -v sclang >/dev/null; then
  echo "== engine compile + NRT renders"
  mkdir -p "$OUT/stub"
  cp "$HERE/CroneEngineStub.sc.stub" "$OUT/stub/CroneEngineStub.sc"
  cat > "$OUT/lang.yaml" <<YAML
includePaths:
  - $OUT/stub
  - $PROJ/lib
excludePaths: []
postInlineWarnings: false
YAML
  # name, then control/value pairs (render.scd): a pluck at 0.1 s, a left-only tone from 5 s
  runs=(
    "t300 time 300 feed 0 mod 1" "t60 time 60 feed 0 mod 1"
    "f0 feed 0" "f45 feed 0.45" "f75 feed 0.75" "f95 feed 0.95" "f100 feed 1" "f100h feed 1 comp 2"
    "dark70 feed 0.7 tone 0" "bright80 feed 0.8 tone 1" "mid80 feed 0.8 tone 0.5"
    "dark100 feed 1 tone 0" "bright100 feed 1 tone 1"
    "cross feed 0.45 cross 1" "mono feed 0.6 field 1" "mw feed 0.6 field 3"
    "c_off clicks 1 time 300 feed 0 mod 1 noise 0" "c_light clicks 1 time 300 feed 0 mod 2 noise 0"
    "c_heavy clicks 1 time 300 feed 0 mod 3 noise 0"
    "byp feed 0.6 trails 0 bypassAt8 1" "dry mix 0"
  )
  for run in "${runs[@]}"; do
    set -- $run; name=$1; shift
    (cd "$OUT" && timeout 120 sclang -l "$OUT/lang.yaml" "$HERE/render.scd" "$OUT" "$name.wav" "$@" > "$OUT/render-$name.log" 2>&1) || true
    grep -q "RENDER DONE" "$OUT/render-$name.log" || { echo "render $name failed, see $OUT/render-$name.log"; exit 1; }
  done
  if command -v uv >/dev/null; then
    $PY "$HERE/check_renders.py" "$OUT"
  fi
  # fx mod effect: compiled beside each fx framework variant (needs a checkout of the fx mod with
  # remote "upstream" = sixolet/fx; the default branch is the sonocircuit-style fork)
  if [ -n "$FX" ] && [ -d "$FX/lib" ]; then
    mkdir -p "$OUT/fx_fork" "$OUT/fx_original"
    cp "$FX"/lib/*.sc "$OUT/fx_fork/"
    git -C "$FX" archive upstream/main lib 2>/dev/null | tar -x -C "$OUT/fx_original" --strip-components=1 || true
    for v in fork original; do
      ls "$OUT/fx_$v"/*.sc >/dev/null 2>&1 || { echo "-- fx $v: no sources, skipped"; continue; }
      echo "-- fx mod effect, $v framework"
      sed "s|excludePaths|  - $OUT/fx_$v\nexcludePaths|" "$OUT/lang.yaml" > "$OUT/lang_fx_$v.yaml"
      mkdir -p "$OUT/fx_$v/out"
      (cd "$OUT" && timeout 120 sclang -l "$OUT/lang_fx_$v.yaml" "$HERE/fx.scd" "$OUT/fx_$v/out" "$v" > "$OUT/render-fx-$v.log" 2>&1) || true
      grep "^OK\|^FAIL\|CHECKS" "$OUT/render-fx-$v.log" || { echo "fx render failed, see $OUT/render-fx-$v.log"; exit 1; }
      grep -q "CHECKS PASSED" "$OUT/render-fx-$v.log" || exit 1
      if command -v uv >/dev/null; then $PY "$HERE/rms.py" "$OUT/fx_$v/out/fx.wav" 0.2,2 3,4; fi
    done
  fi
  if [ -n "$FX_RACK" ] && [ -f "$FX_RACK/lib/FxUnit.sc" ]; then
    echo "-- fx rack effect (vehka/fx): native unit, def, NRT render (volume -6 dB at 2 s: rms halves)"
    mkdir -p "$OUT/fx_rack/out"
    cp "$FX_RACK"/lib/*.sc "$OUT/fx_rack/"
    sed "s|excludePaths|  - $OUT/fx_rack\nexcludePaths|" "$OUT/lang.yaml" > "$OUT/lang_fx_rack.yaml"
    (cd "$OUT" && timeout 120 sclang -l "$OUT/lang_fx_rack.yaml" "$HERE/fx_rack.scd" "$OUT/fx_rack/out" > "$OUT/render-fx-rack.log" 2>&1) || true
    grep "^OK\|^FAIL\|CHECKS" "$OUT/render-fx-rack.log" || { echo "fx rack render failed, see $OUT/render-fx-rack.log"; exit 1; }
    grep -q "CHECKS PASSED" "$OUT/render-fx-rack.log" || exit 1
    if command -v uv >/dev/null; then
      $PY -c "
import sys, numpy as np, soundfile as sf
x, sr = sf.read(sys.argv[1]); assert not np.isnan(x).any()
a, b = [np.sqrt((x[int(t0*sr):int(t1*sr)]**2).mean()) for t0, t1 in ((1.2, 2), (3.0, 4))]
print(f'   rack render: rms {a:.4f} -> {b:.4f} after volume -6 dB (ratio {b/a:.2f}, expect ~0.5)')
assert 0.45 < b / a < 0.55" "$OUT/fx_rack/out/fx_rack.wav"
    fi
  fi
fi
echo "== done"
