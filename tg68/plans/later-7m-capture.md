# Later: a calibrated 7 MHz sample point (input delay on the 7M pin)

Status: **planned for later** (3 December 2026). Glen: "plan it for a
later step, I'd like to complete the next set of optimisations already
planned first." Not started; no branch yet.

## Goal

Choose where the 7 MHz clock is sampled instead of living with where it
lands: at every calibration (power-up and each speed switch), move the 7M
pin's input delay until the sample sits in the middle of the quiet part
of the 7M period, at every speed, on every build and every board.

## Why (what Glen saw)

- step27_dpred seed 11 at 22x, 3 December 2026: the LED went pink/white
  (red: `ph_slip`) during a long Frontier CPU timedemo run, the Amiga
  kept running. `speed`: $F716 = aligner slipped, both 7M samples moved
  since the calibration, the rising sample in use after one automatic
  swap (n_swap 1). exp_22x_7m (PLLs fed from 7 MHz) after its 22x run:
  $6716, both samples moved, no slip.
- At 22x the two samples (the fast clock's rising and falling edges) are
  3.2 ns apart; where they sit against the 7M edge is set by the PLL
  phase and the clock network (speed mux, DCCA), not by this logic. The
  pin -> sampler data path is ~1.0-1.3 ns on every kept SDF.
- Feeding the PLLs from 7 MHz does not fix it: both feeds are phase-
  locked to the 7M already (the ICS570B makes the 12x clock from the
  Amiga's); the 7 MHz feed adds jitter (the ECP5 PLL is rated from 8 MHz
  and would multiply by 88). The sampler sees the raw 7M pin either way.

## Background (files and signals)

- `base64_tg68_top.sv`: `s_7m_fall` (negedge) / `s_7m_rise` (posedge)
  from `clk_7m` (pin C7, input only), the two streams `s_7m` / `s_7m_r`,
  `edge_7m_f` / `edge_7m_r`, `smp_r` picks one; the calibration
  (`cal_go`, `cal_jr`, `cal_jf`, CAL_EDGES) counts edges whose phase
  moved; the aligner (`ph`, `ph_locked`, `slip_cnt`, SLIP_TOL, `ph_slip`);
  the automatic swap (`n_swap_r`, AUTO_N 4). Status: `spd_stat` (bits
  15-12), `spd_stat2` (n_swap), read by `speed`.
- History: docs/HISTORY.md, steps 13, 13b, 14b (why both edges, the
  rising sample at 12x, the swap).

## The idea, to be worked out

1. A `DELAYF` (dynamic input delay, 128 taps, ~25 ps each by the data
   sheet: ~3.2 ns, half a 22x clock) between the 7M pad and its two
   samplers, in the I/O cell. Check first that nextpnr-ecp5 (the patched
   build) packs a DELAYF on an input-only pin and that ecppack writes it;
   the step 24 IDDR finding (no IDDR when the pin also feeds the fabric)
   does not apply: C7 is input only.
2. Calibration sweep: for each tap setting (stepped with MOVE /
   DIRECTION, or LOADN back to 0), count edges whose phase moved over a
   short window, as `cal_jr` / `cal_jf` do now; find the run of quiet
   taps and park in its middle (for the stream in use). Keep the two-
   stream choice as the coarse step.
3. Keep the automatic swap and the aligner as they are, as a fallback.
4. `speed` reports the chosen tap (a status register field) so Glen can
   see it per speed.

## Questions to answer before building

- The real tap size on this part (the sweep measures it: taps per 7M
  transition width).
- Whether a sweep fits the existing calibration time (~9 ms per switch,
  0.33 s at power-up) or needs a longer one.
- Whether the timing check must see the delay (no: it is a pad -> first
  register path, like the SDRAM pins, but its value is measured on the
  board, not modelled).

## Tests

- Sim: a DELAYF model with a tap delay; the existing CAL_TEST / CAL_DRIFT
  benches with the 7M edge stepped across the sample; the calibration
  must park it in the middle; a mutant that parks at tap 0 fails.
- Hardware: `speed` status after long runs at each speed (no slips, no
  movement bits), on Glen's board.

## Acceptance

No `ph_slip` and no automatic swap during long runs at 22x; benchmarks
unchanged (it costs no clock).
