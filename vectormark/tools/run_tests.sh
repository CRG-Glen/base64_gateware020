#!/bin/sh
# All automated tests: build, the host/vamos checksum, the emulator runs.
#   sh tools/run_tests.sh          (ECS and AGA, Kickstart from uae_run.py's search)
set -e
cd "$(dirname "$0")/.."
make -s
# 1. CPU-only code: vamos must print what the host build prints
want=$(gcc -O2 -o build/host_cputest test/host_cputest.c && build/host_cputest)
got=$(vamos -C 68030 build/cputest)
[ "$want" = "$got" ] || { echo "FAIL cputest: host '$want' vamos '$got'"; exit 1; }
echo "PASS cputest (vamos = host: $got)"
# 2. chipset smoke test in the emulator, ECS and AGA
for m in ecs aga; do
    out=$(python3 tools/uae_run.py --model $m --shot build/chiptest_$m.png build/chiptest)
    echo "$out" | grep -q "^blit_fills_50_frames [1-9]" || { echo "FAIL chiptest $m:"; echo "$out"; exit 1; }
    echo "PASS chiptest $m (screenshot build/chiptest_$m.png)"
done
