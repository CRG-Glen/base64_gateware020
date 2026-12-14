#!/bin/sh
# Study, phase 4: the clock-enable form of the two-clock micro-op, routed.
# cc_wrap with -DCC_PHCLK: the core has its clock enable (UOP2T = 1), the
# clock is the fabric clock, and the phase register has a clock pin of its
# own (clk2), so nextpnr lists phase -> enable as a crossing with its own
# longest delay. Two numbers come out for each seed:
#   clk2 -> clk   phase register -> every enable: must fit ONE clock
#                 (11.75 ns at 12x, 6.41 at 22x)
#   clk  -> clk   everything else: two-clock paths (23.5 ns at 12x), which
#                 nextpnr times as one, so its FAIL there is expected
# Run from anywhere after ucode/uasm.py. Outputs: build/study_core_ce/.
set -e
cd "$(dirname "$0")/.."            # study/core
OUT=../../build/study_core_ce
mkdir -p "$OUT"
YOSYS=${YOSYS:-yowasp-yosys}; NEXTPNR=${NEXTPNR:-yowasp-nextpnr-ecp5}
SRC="rtl/cc_regfile.v rtl/cc_alu.v rtl/cc_au.v rtl/cc_shift.v rtl/cc_muldiv.v rtl/cc_flags.v rtl/cc_aux.v rtl/cc_fetch.v rtl/cc_mem.v rtl/cc_seq.v rtl/cc_core.v rtl/cc_wrap.v"
[ -n "$SKIP_SYNTH" ] || $YOSYS -q -l "$OUT/synth.log" -p "read_verilog -DCC_PHCLK -Irtl $SRC; synth_ecp5 -abc9 -top cc_wrap -json $OUT/cc_wrap.json; tee -o $OUT/stat.txt stat"
cd ../..
OUT=build/study_core_ce
for s in ${SEEDS:-1 2 3 4}; do
  d=$OUT/s$s; mkdir -p $d
  $NEXTPNR --25k --package CABGA256 --speed 6 --json $OUT/cc_wrap.json \
    --freq 85.13 --seed $s --placer static --router router1 \
    --timing-allow-fail --report $d/report.json -q -l $d/nextpnr.log &
done
wait
for s in ${SEEDS:-1 2 3 4}; do
  echo "seed $s"; grep "Max frequency\|Max delay" $OUT/s$s/nextpnr.log | tail -4 | sed 's/^Info: /  /'
done
