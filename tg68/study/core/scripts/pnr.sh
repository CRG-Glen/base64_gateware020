#!/bin/sh
# Study: place and route the standalone top (cc_wrap) with stock
# yowasp-nextpnr-ecp5, the project's placer and router, 4 seeds at each of
# two targets. Phase 3: the top's clock is the micro-op clock (half the
# fabric clock), so the targets are 42.56 MHz (12x) and 78.03 MHz (22x).
# FREQS="85.13 156.07" gives phase 2's targets.
# Run after synth.sh. Outputs: build/study_core/f<freq>_s<seed>/.
cd "$(dirname "$0")/../../.."      # tg68/
OUT=build/study_core${TAG:+_$TAG}
NEXTPNR=${NEXTPNR:-yowasp-nextpnr-ecp5}
for f in ${FREQS:-42.56 78.03}; do
  for s in ${SEEDS:-1 2 3 4}; do
    d=$OUT/f${f}_s$s
    mkdir -p $d
    $NEXTPNR --25k --package CABGA256 --speed 6 --json $OUT/cc_wrap.json \
      --freq $f --seed $s --placer static --router router1 \
      --timing-allow-fail --report $d/report.json -q -l $d/nextpnr.log &
  done
done
wait
python3 study/core/scripts/report.py $OUT
