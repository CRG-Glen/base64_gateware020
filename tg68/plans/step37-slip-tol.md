# Step 37: the 7 MHz aligner trusts its clock more (slip tolerance)

Status: **done: runs on Glen's board at 22x** (7 December 2026). Glen: "plan the slip tolerance
change". Branch `step37-slip-tol`: step 36 (`step36-late-select`) with
step 35a's quarter samples and move counts merged in, so the hardware
test shows the result.

## Goal

At 22x the 7 MHz aligner never re-locks on noise. The red-LED slips seen
on steps 27 and 32 (and the swap right after switching to 22x on D1/D2)
stop, and nothing else changes.

## Why (Glen's measurements, step 35a on 36, 7 December 2026)

- 12x, 107 s: three of the four samples 0 moves in 761M edges; one
  (quarter, on the transition) 30,670.
- 22x, 6.7 min of Frontier CPU: the transition sits at the rising sample
  (65,535+); the quarter samples 1.6 ns away 31,186 and 2,794; **the
  falling sample in use, 3.2 ns away, 60 (1 in 47M edges)**. The rates in
  the first 46 ms and over the 6.7 minutes match: **noise with a long
  tail, no drift**. No slip in that run.
- The noise is on the raw 7M pin (C7), sampled by the clean clock: the
  ICS570B and the FPGA PLLs filter the 7 MHz into a low-jitter 12x / 16x
  / 20x / 22x, but the samplers see the motherboard's edge as it is. At
  12x half a period is 5.9 ns and the tail does not reach it; at 22x it
  is 3.2 ns and it does, now and then.
- The aligner's phase counter `ph` already free-runs from that clean
  clock (a divider): the edges only check it. Today it re-locks after 4
  disagreeing edges in a row (`SLIP_TOL` 3, 2-bit `slip_cnt`), and the
  automatic swap (`swap_req`) fires after the stream in use moved 4 times
  in all since the calibration (`AUTO_N`), so isolated noise can trigger
  it on a build where the other stream is clean.

## Background (base64_tg68_top.sv)

`ph`, `ph_top`, `PHASE_OFS`, `slip_cnt`, `SLIP_TOL`, `ph_locked`,
`ph_slip` (sticky, red LED), `tick_rq` (uses `slip_cnt == SLIP_TOL`);
`swap_req` / `AUTO_N` / `jit_f` / `jit_r`; spd_stat bit 15 = ph_slip.

## The change

1. `SLIP_TOL` 3 -> 15, `slip_cnt` 4 bits (re-lock after 16 disagreeing
   edges in a row, ~2.3 us of 7 MHz). A genuine re-lock (power-up, a
   speed switch) does not use it: `ph_locked` is clear then and every
   edge acquires.
2. The automatic swap: the stream in use must have moved `AUTO_N` (4)
   times **within 4096 7M edges** (0.6 ms), not in all since the
   calibration: a rate, not a total. Noise at 1 in 47M edges never
   reaches it; a stream that has drifted onto the edge does at once.
3. Report: the longest run of disagreeing edges the aligner has seen
   since the calibration (`slip_max`, 4 bits) in +$F01A; `speed` 2.0
   prints it, so the hardware test shows how close noise came to 16.

## Tests

- New tb define `SLIP_TEST`: the 7M model delays its edges by one fast
  clock for bursts of 1, 3, 8 and 15 edges at set times (the aligner must
  not slip, `slip_max` must read the longest burst), then for good (it
  must re-lock after 16, once, `ph_slip` set).
- CAL_DRIFT: the drifted stream is still swapped out (its moves are
  frequent). CAL_TEST, bus, top, fastmem, every bench: identical to step
  36 (+ the counts).
- Mutants: `SLIP_TOL` left at 3 (SLIP_TEST's 8-edge burst slips); the
  swap window removed (a noise test: isolated moves spread over many
  windows must not swap).

## Numbers that must not move

Every bench's clock and step counts.

## Acceptance

Sims pass; a build within the 22x margin of step 36 + counts (1.65x);
Glen: long 22x Frontier runs, no slip, no swap, `slip_max` small.

## Fallbacks and stop conditions

- If `slip_max` on hardware reaches 16 (bursts that long): report: then
  the noise is not random tails but something structured (a bus event on
  the 7M line), and a scope on C7 is the next step.

## Log

(the builder writes here)
- Glen's 22x counts (step35a_on_36, 6.7 min of Frontier CPU): falling
  (in use) 60, rising 65,535+, quarter 31,186, inverted quarter 2,794;
  rates the same in the first 46 ms: noise, no drift. Glen: the Amiga's
  clocks are noisy; a Schmitt buffer adds ~2-4 ns (harmless: the
  calibration places the sample). The FPGA's own input already has
  hysteresis: nextpnr sets PIOx.HYSTERESIS ON for every input by default
  (C7 = MIB_R0C27 PIOA: ON).
- As planned (commit 87e3abf): SLIP_TOL 15 (`SLIP_TOL_DEFAULT`), 4-bit
  slip_cnt; swap after 4 moves within 4096 7M edges; slip_max at +$F01A;
  speed 2.0. SLIP_TEST (top): bursts 1, 3, 8, 15 -> no slip, longest 15;
  permanent shift -> one re-lock. Mutant SLIP_TOL 3: slips in the bursts
  (caught). The swap window has no test of its own (CAL_DRIFT still
  swaps once).
- Regression: benches, bus, top, isa identical to step 34; fastmem as
  step 35a + three more status reads; CAL_TEST / CAL_DRIFT (PERF 1 and 0)
  pass. CAL_DRIFT reads +$F01A = 5: the drift test's real disagreeing
  run before its swap (would have slipped at the old 4).
- Build seeds 1-8: 5 of 8, best 1.674x (seed 1, +0.90 ns); 1.693x (2).
  Seeds 9-24: 15 of 16 (20 of 24 in all). **Seed 9: +1.27 ns, 1.176x /
  1.470x / 1.616x**, pins 3.31 / 1.99; 21 1.632x. Test bitstream: seed 9,
  `bitstreams/step37_slip_tol/`.
- **Glen, hardware (seed 9, step37_slip_tol), 7 December 2026:**
  12x, ~40 s: rising in use 0 moves, longest run 0; inverted quarter 40
  ($170C / $0500). 22x after the switch (0.15 s): rising in use 0;
  falling 65,535, quarter 5,642 ($3716 / $2300). **22x after 5 Frontier
  CPU runs (~8.6 min, 3.6 billion edges): rising in use 0 moves, longest
  run 0, no slip, no swap**; falling and quarter 65,535, inverted
  quarter 0. On this build the noise tail never reached the sample in
  use, so the new tolerance was not exercised on hardware (step 35a on
  36's build had 60 isolated hits in 6.7 min; SLIP_TEST covers that).

