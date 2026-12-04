Base64 TG68: STEP 31 TEST, jump-target fetches in 4 clocks (an early
instruction-cache lookup from the CPU's address register). Branch
step31-early-fetch (source: build 2, commit 21be723, the branch's RTL),
build.py --kopt-on (fast branches on from power-on), the patched nextpnr.
Not a release.

step30_wpair4 + a fetch the fetch predictor did not guess (after a taken
branch, jsr, rts, jmp) completes in 4 clocks instead of 5 when it hits the
instruction cache. Kernel change 8 brings out the register the CPU's
address is made from. Sim: bench c -2.0%, read / copy -4%.

Seed 8 of build 2 (8 of 8 passed at 12x, pins included): worst 1T
+0.90 ns; 1.22x / 1.52x / 1.67x at 16x / 20x / 22x. 22x is about 1% past
the most that has run on Glen's board (1.66x); 12x to 20x are inside
proven margins. SDRAM pins 3.06 / 2.06 ns.

Test: the usual set at 12x and 22x; at 22x the Frontier CPU timedemo
several times in a row, and the LED colour and the speed status after.
If 22x is unstable, 20x (1.52x) is the fallback.
