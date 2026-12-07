Base64 TG68: v2.2 RELEASE CANDIDATE. Branch release-v2.2 (step 37 with
the 7 MHz diagnostics switched off), build.py --kopt-on, the patched
nextpnr. The design is step 37's (the same CPU as steps 32-37); only the
quarter-phase clock and the move counters are gone, and speed 2.1
reports just the clock, the speeds offered and whether the 7 MHz timing
slipped.

Seed 4 of 8 (7 of 8 pass at 12x, pins included): worst 1T +1.32 ns;
1.17x / 1.46x / 1.61x at 16x / 20x / 22x (the best 22x margin yet).

Test before the release: every speed (12x, 16x, 20x, 22x), the usual
benchmark set caches on and off (these numbers go into the README's
table), SD card, and at 22x long Frontier CPU runs, then `speed`
(it should say "7 MHz timing: OK").
