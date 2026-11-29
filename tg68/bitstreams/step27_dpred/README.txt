Base64 TG68: STEP 27 TEST, data-cache hits in 4 clocks (a data-read
predictor). Branch step27-dpred, build.py --kopt-on (fast branches on from
power-on). Built with the patched nextpnr (scripts/build_nextpnr.sh).
Not a release.

step26c_pairs + after every CPU step the data cache reads ahead at the
last data read's address plus its size; a data read (word or 32-bit pair)
there completes in 4 clocks instead of 5. Sim: bench c -1.7%, sequential
long reads -4%; nothing else slower.

Seed 11 of 24 (all 24 pass at 12x, pins included): worst 1T +1.22 ns;
1.18x / 1.48x / 1.62x at 16x / 20x / 22x (step26c_pairs 1.61x, v2.1
1.66x); SDRAM pins 3.11 / 1.99 ns.

Test: the usual set at 12x and 22x (SysInfo, AIBB MemTest, xSysInfo,
Frontier and Frontier CPU timedemos), caches on and off, and at 22x the
Frontier CPU timedemo several times in a row.
