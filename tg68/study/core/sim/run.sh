#!/bin/sh
# Compact core study, phase 3: build and run the soft core's bench.
#   sh study/core/sim/run.sh build            assemble the microcode, build the bench (and -DUOP1T's)
#   sh study/core/sim/run.sh smoke            a few instructions (sim/smoke.s)
#   sh study/core/sim/run.sh isa [seed] [n]   the ISA test for the subset, against TG68K's results
#   sh study/core/sim/run.sh sup [seed] [n]   stage A1: the supervisor and exception test (gen_sup.py), the same way;
#                                             every case must be equal (GENF="--only trace" and the like pass through)
#   sh study/core/sim/run.sh op               bench op's instructions that are in the subset
#   sh study/core/sim/run.sh c                bench c
# DLAT / FLAT: the memory model's latencies in clocks (default 1 1).
# AMODEL="+amodel=1 [+lsd=4 +lrow=4 +lchip=46 ...]": phase 4's adapter model
# instead (tb_cc.sv's header; ADAPTER.md section 5). CASD="--defsym NOCACHE=1"
# runs bench c with the caches off. BIN=tb_cc1 runs
# the one-clock micro-op build. Everything is written to tg68/build/study_sim/;
# nothing under tg68/sim or tg68/rtl is changed (the TG68K reference for the
# ISA test is built there from those sources, run in the build folder).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$HERE/.."; TG="$HERE/../../.."
B="$TG/build/study_sim"; mkdir -p "$B"
AS="m68k-linux-gnu-as -m68020"; LD="m68k-linux-gnu-ld -Ttext=0"; OC="m68k-linux-gnu-objcopy -O binary"
BIN=${BIN:-tb_cc}
RTL="cc_regfile.v cc_alu.v cc_au.v cc_shift.v cc_muldiv.v cc_flags.v cc_aux.v cc_fetch.v cc_mem.v cc_seq.v cc_core.v"
words() { python3 -I -c "
import sys
d=open(sys.argv[1],'rb').read(); d+=bytes(len(d)%2)
open(sys.argv[2],'w').write('\n'.join('%02x%02x'%(d[i],d[i+1]) for i in range(0,len(d),2))+'\n')" "$1" "$2"; }
build() {
  (cd "$CORE" && python3 -I ucode/uasm.py)
  for v in tb_cc tb_cc1; do
    D=; [ $v = tb_cc1 ] && D=-DUOP1T
    (cd "$CORE" && verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O2 --top-module tb $D -Irtl \
       sim/tb_cc.sv $(for f in $RTL; do echo rtl/$f; done) --Mdir "$B/obj_$v" -o $v > "$B/build_$v.log" 2>&1) || { tail -20 "$B/build_$v.log"; exit 1; }
  done
}
run() { (cd "$CORE" && "$B/obj_$BIN/$BIN" +img="$B/$1.mem" +dlat=${DLAT:-1} +flat=${FLAT:-1} $AMODEL $2 $3 $4); }
asm() { (cd "$B" && $AS $3 -o $2.o "$1" && $LD -o $2.elf $2.o 2>/dev/null && $OC $2.elf $2.bin) && words "$B/$2.bin" "$B/$2.mem"; }
case "${1:-isa}" in
build) build ;;
smoke) build; asm "$HERE/smoke.s" smoke; run smoke $TRACE ;;
isa|sup)
  build
  SEED=${2:-1}; N=${3:-10}
  if [ "$1" = sup ]; then
    python3 -I "$HERE/gen_sup.py" --seed $SEED --n $N $GENF --out "$B/isa_test.s"; export STRICT=1
  else
    python3 -I "$TG/sim/gen_isa.py" --seed $SEED --n $N --only "$(cat "$HERE/isa_forms.txt")" --out "$B/isa_test.s"
  fi
  asm "$B/isa_test.s" isa
  # TG68K's results for the same program: tb_isa.sv with the built core
  if [ ! -x "$B/obj_tg/tb_isa" ]; then
    (cd "$TG/sim" && verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O2 --top-module tb tb_isa.sv \
       ../rtl/base64_tg68/tg68_bus.v trellis_ff.v ../rtl/tg68/tg68_020_b1.v --Mdir "$B/obj_tg" -o tb_isa > "$B/build_tg.log" 2>&1)
  fi
  (cd "$B" && ./obj_tg/tb_isa | tail -4 && cp isa_out.hex tg_out.hex)
  run isa +out="$B/cc_out.hex" $TRACE
  python3 -I "$HERE/cc_cmp.py" "$B" ;;
c)
  # bench c: tg68/sim's program and its loader, unchanged
  build
  (cd "$B" && m68k-linux-gnu-gcc -m68020 -O2 -fomit-frame-pointer -ffreestanding -fno-builtin -fno-pic -fno-pie \
     -fno-tree-loop-distribute-patterns -fno-asynchronous-unwind-tables -c -o bc.o "$TG/sim/bench_c.c" &&
   m68k-linux-gnu-ld -T "$TG/sim/bench_c.ld" -o bc.elf bc.o 2>/dev/null && m68k-linux-gnu-objcopy -O binary bc.elf cimg.bin)
  asm "$TG/sim/test_c.s" tc "$CASD"
  run tc +oph $TRACE > "$B/c.log"; grep -v "^OPH\|^- \|^I \|^  [RW]" "$B/c.log"
  python3 -I "$TG/sim/ophist.py" < "$B/c.log" > "$B/c_hist.txt"; head -3 "$B/c_hist.txt" ;;
op)
  build
  (cd "$B" && python3 -I "$HERE/gen_op_cc.py" "$TG/sim/gen_op.py" asm)
  asm "$B/test_op.s" top
  run top > "$B/op.log"; grep -v "^OPMARK\|^- " "$B/op.log"
  python3 -I "$HERE/gen_op_cc.py" "$TG/sim/gen_op.py" report "$B/tg_op.txt" < "$B/op.log" ;;
*) echo "what is $1"; exit 1 ;;
esac
