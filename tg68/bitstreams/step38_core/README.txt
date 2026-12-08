Base64 TG68: STEP 38 TEST (the CPU core push). Branch step38-core (on
v2.2), build.py --kopt-on, the patched nextpnr. Not a release.

v2.2 + nine changes to the CPU core itself (kernel changes 9-17), fewer
CPU steps for the same instructions:
  - 32-bit extension words fetched as one pair at any even address
  - divide: three quotient bits a step (divu/divs.w 18 -> 9 steps,
    .l 36 -> 16)
  - lea / pea / jsr / jmp: the address on a second adder (one step fewer
    for d16(An), abs, d16(PC), indexed forms)
  - indexed addressing d8(An,Xn) / d8(PC,Xn): one step fewer for every
    instruction that uses it
  - jsr (An): one step fewer
  - movem (An) / (An)+ / -(An): two steps fewer (one for (An)+ loads)
  - a timing fix on the PC adder
Simulated: bench c (compiled C) -4.7% clocks against v2.2; every ISA test
(1,830 cases, plus ~35,000 targeted ones) gives v2.1's results.

Seed 9 of 16 (14 of 16 pass at 12x, pins included): worst 1T +1.13 ns;
1.19x / 1.49x / 1.64x at 16x / 20x / 22x (v2.2's release seed: 1.61x at
22x; the board has run up to 1.67x).

Test: as v2.2 (speed 2.1): every speed, SysInfo / AIBB / xSysInfo, a long
22x Frontier CPU run, `speed` afterwards. Expect SysInfo Dhrystones up
(it divides and calls a lot); anything that misbehaves (a crash, a wrong
result, a program that worked on v2.2 and not here) matters more than the
numbers: this step changes how instructions run.
