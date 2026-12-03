Base64 TG68: STEP 30 TEST, 32-bit writes to fast RAM in 4 clocks. Branch
step30-wpair4, build.py --kopt-on (fast branches on from power-on), the
patched nextpnr (scripts/build_nextpnr.sh). Not a release.

step27_dpred + a 32-bit pair write to fast RAM (pushes, movem, move.l to
memory) completes in 4 clocks instead of 5. Sim: bench c -0.8%, copy
-1.9%; nothing slower.

Seed 1 of 8 (all 8 pass at 12x, pins included): worst 1T +1.59 ns;
1.15x / 1.42x / 1.57x at 16x / 20x / 22x (step27_dpred 1.62x, v2.1
1.66x); SDRAM pins 3.02 / 1.83 ns.

Test: the usual set at 12x and 22x, caches on and off, and at 22x the
Frontier CPU timedemo several times in a row; note the speed status and
the LED colour after the 22x run (step 27's run once slipped the 7 MHz
capture at 22x).
