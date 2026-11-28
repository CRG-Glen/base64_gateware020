Base64 TG68: STEP 26c TEST, 32-bit pairs at any even address + the SDRAM
read capture placed next to its pins (step 26d). Branch step26c-calls,
build.py --kopt-on (fast branches on from power-on, as step26b_kon).
Not a release.

What is new since step26b_kon:
- 32-bit reads and writes at word-aligned (2 mod 4) addresses go as one
  pair, like aligned ones (sim: bench c -4.6%, -9.3% against v2.1).
- The 64 SDRAM read registers are fixed in place beside their pins, so the
  SDRAM pin timing no longer depends on the seed: all 4 seeds built pass
  (pins 3.00-3.26 / 1.97-2.19 ns, limits 4.50 / 1.55).
- Built with nextpnr from source (master 87109b99 + a placer fix,
  scripts/build_nextpnr.sh), not the yowasp 0.11.1 of v2.1.

This is seed 4: worst 1T +1.31 ns; 1.17x / 1.46x / 1.61x at 16x / 20x / 22x
(v2.1: 1.66x at 22x).

Test: the usual set at 12x and 22x (SysInfo, AIBB MemTest, xSysInfo,
Frontier CPU timedemo), a cold boot or two, and at 22x the Frontier CPU
timedemo several times in a row.
