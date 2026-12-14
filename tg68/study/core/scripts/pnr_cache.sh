#!/bin/sh
# Study, phase 4: the core with both caches' RAMs and tag compares on its
# ports (rtl/cc_wrapc.v), routed in the divided-clock form: 42.56 MHz is
# the two-clock budget at 12x (23.5 ns), 78.03 MHz at 22x. The worst path
# says whether a cache hit fits inside one micro-op (ADAPTER.md section 6).
# Outputs: build/study_core_cache/.
set -e
cd "$(dirname "$0")/.."            # study/core
OUT=../../build/study_core_cache
mkdir -p "$OUT"
YOSYS=${YOSYS:-yowasp-yosys}; NEXTPNR=${NEXTPNR:-yowasp-nextpnr-ecp5}
SRC="rtl/cc_regfile.v rtl/cc_alu.v rtl/cc_au.v rtl/cc_shift.v rtl/cc_muldiv.v rtl/cc_flags.v rtl/cc_aux.v rtl/cc_fetch.v rtl/cc_mem.v rtl/cc_seq.v rtl/cc_core.v rtl/cc_wrapc.v"
[ -n "$SKIP_SYNTH" ] || $YOSYS -q -l "$OUT/synth.log" -p "read_verilog -Irtl $SRC; synth_ecp5 -abc9 -top cc_wrapc -json $OUT/cc_wrapc.json; tee -o $OUT/stat.txt stat"
cd ../..
OUT=build/study_core_cache
for s in ${SEEDS:-1 2 3 4}; do
  d=$OUT/f42.56_s$s; mkdir -p $d
  $NEXTPNR --25k --package CABGA256 --speed 6 --json $OUT/cc_wrapc.json \
    --freq 42.56 --seed $s --placer static --router router1 \
    --timing-allow-fail --report $d/report.json -q -l $d/nextpnr.log &
done
wait
python3 study/core/scripts/report.py $OUT
