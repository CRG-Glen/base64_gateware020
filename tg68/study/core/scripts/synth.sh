#!/bin/sh
# Study: synthesize the compact core three ways.
#   hier  core alone, hierarchy kept: LUT4 per block
#   flat  core alone, flattened: the size to compare with TG68K's 9,560
#   wrap  the standalone top (cc_wrap), flattened: the netlist for nextpnr
# Run from tg68/ with yowasp-yosys on PATH, after ucode/uasm.py (the ROMs'
# contents are mem/*.mem). Outputs in build/study_core/. TAG=<name> names
# the output folder. The core alone is built with the clock enable
# (UOP2T = 1), the wrapper without (see cc_wrap.v).
set -e
cd "$(dirname "$0")/.."            # study/core: the ROM paths are relative to it
OUT=../../build/study_core${TAG:+_$TAG}
mkdir -p "$OUT"
YOSYS=${YOSYS:-yowasp-yosys}
SRC="rtl/cc_regfile.v rtl/cc_alu.v rtl/cc_au.v rtl/cc_shift.v rtl/cc_muldiv.v rtl/cc_flags.v rtl/cc_aux.v rtl/cc_fetch.v rtl/cc_mem.v rtl/cc_seq.v rtl/cc_core.v rtl/cc_wrap.v"
RD="read_verilog -Irtl $SRC"
$YOSYS -q -l "$OUT/synth_hier.log" -p "$RD; synth_ecp5 -abc9 -top cc_core -noflatten; tee -o $OUT/stat_hier.txt stat" &
$YOSYS -q -l "$OUT/synth_flat.log" -p "$RD; synth_ecp5 -abc9 -top cc_core; tee -o $OUT/stat_flat.txt stat" &
$YOSYS -q -l "$OUT/synth_wrap.log" -p "$RD; synth_ecp5 -abc9 -top cc_wrap -json $OUT/cc_wrap.json; tee -o $OUT/stat_wrap.txt stat" &
wait
echo "done: $OUT"
