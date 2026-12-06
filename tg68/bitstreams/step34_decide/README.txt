Base64 TG68: DIAGNOSTIC D1, step 34 alone (no 7 MHz changes). Branch
step34-decide, build.py --kopt-on, the patched nextpnr. Not a release.

step32_sdram_req + step 34: two terms of the step decision (the cache-on
bit and the fetch-hit register terms) worked out a clock earlier. The CPU
does exactly what step 32 does, clock for clock (every simulation
identical). The 7 MHz capture is step 32's (no input delay, no sweep), and
`speed` here is step 32's version.

Seed 7: worst 1T +1.13 ns; 1.19x / 1.49x / 1.64x at 16x / 20x / 22x
(step 32's tested build 1.62x); SDRAM pins pass.

Why: step33b_7m_delay crashed at 22x with a clean 7 MHz capture ($1716).
If this one runs at 22x (SysInfo, Frontier CPU timedemo), step 34 is not
the cause; if it crashes the same way, it is.
