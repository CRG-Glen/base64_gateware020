Base64 TG68: STEP 37 TEST, the 7 MHz aligner rides out noise. Branch
step37-slip-tol (step 36 + step 35a's counters + this), build.py
--kopt-on, the patched nextpnr. Not a release.

- The 7 MHz phase counter (a clean copy of the Amiga's 7 MHz, divided from
  the PLL clock) re-locks to the raw pin only after 16 disagreeing edges
  in a row (about 2.3 us), not 4. Your counts at 22x showed only
  isolated noise hits (60 in 6.7 minutes on the sample in use), no
  drift.
- The automatic sample swap needs 4 moves within 0.6 ms (4096 edges),
  not 4 in all since the calibration, so scattered noise no longer adds
  up to a swap.
- The CPU is the same as steps 32-36 (every simulation identical).

Seed 9 of 24 (20 of 24 pass at 12x, pins included): worst 1T +1.27 ns;
1.18x / 1.47x / 1.62x at 16x / 20x / 22x (the best 22x margin yet).

speed 2.0 (in this folder) adds:
  longest run of disagreeing 7 MHz edges: N (the aligner re-locks at 16)
(since the last calibration, i.e. speed switch).

Test: at 22x the long Frontier CPU runs (and anything else you like),
then `speed`: LED colour, the moves line, the longest run, the swap
count and both register values. Expected: no slip, no swap, a longest
run of 1 or 2.
