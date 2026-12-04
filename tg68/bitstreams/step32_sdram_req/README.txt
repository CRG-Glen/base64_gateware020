Base64 TG68: STEP 32 TEST, SDRAM requests a clock sooner. Branch
step32-sdram-req, build.py --kopt-on (fast branches on from power-on),
the patched nextpnr. Not a release.

step31_early_fetch + a fast RAM access that misses the caches (or every
access, with the caches off) reaches the SDRAM controller on the clock the
CPU side decides it, not a clock later, whenever the SDRAM address is
already settled. Sim: caches off -8.8%, uncached reads -6.7%, copy -3%,
compiled C with the caches on -0.3%.

Seed 21 of 32 (30 of 32 pass at 12x, pins included): worst 1T +1.23 ns;
1.16x / 1.45x / 1.62x at 16x / 20x / 22x (step 31's tested build 1.674x);
SDRAM pins 3.23 / 2.06 ns.

Test: the usual set at 12x and 22x, caches on AND off (caches off is where
this step shows), a WHDLoad game if you have one, and at 22x the Frontier
CPU timedemo several times in a row; LED colour and speed status after.
