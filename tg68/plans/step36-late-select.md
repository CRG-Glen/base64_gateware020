# Step 36: the hit compares off the head of the step decision

Status: **planned, building** (7 December 2026). Glen: "Fix the compares
first" (step 35a's measurement builds could not be made safe for 22x).
Branch `step36-late-select`, from `step34-decide`; step 35a's counts go
on top afterwards.

## Goal

The design's deepest 1T paths stop depending on luck: small additions
(step 35a's counters: 9 of 24 / 1 of 8 seeds, 1.745x) build like step 34
alone (8 of 8, 1.638x). The CPU and everything on the Amiga's pins behave
exactly as now: every sim identical, clock for clock.

## Why (measured, step 35a's plan log)

After step 34 the near-failing paths start at the two tag compares (CCMP's
`ic_qt_x == cc_want_k`, DECIDE's early-fetch `ef_tq == ef_t`); the hits
pick between `step()` and the cycle-start branch, so they sit at the head
of every register DECIDE / CCMP write. Ends over step 33's 32 seeds (118
paths within 0.3 ns): `bus_berr` 34, `k_din` 21, `dp_fast` 20, SDRAM
`open_row` 16, `core_fc` 14, then `q`, `cnt`, `k_clkena_lw2_n`.

## The change

Stage 1 (internal registers whose value matters only on the miss path; no
pin-visible register changes):
1. `bus_berr`: written in WAIT, read only in LATCH, and every old-route
   cycle passes WAIT before LATCH: the six clears elsewhere (CCMP hit,
   DECIDE posted write, pf_take, FINISH...) are redundant. Removed.
2. `dp_fast`: read only in CCMP (a miss) and CFREE (after CCMP), both
   entered only through DECIDE's cycle start, on the clock it is loaded.
   Loaded on every DECIDE clock instead of in `cyc_begin`.

Stage 2 (if stage 1 is not enough): a late select for `q`, `cnt` and the
clkena registers (the decision for hit and for miss in parallel, `keep`
boundaries so synthesis cannot merge the compare back into the head).

Not touched: `a_r`, `fc_r` (`core_fc`), `eRWn`: they reach the Amiga's
pins, and loading them on a hit would change pin activity.

## Tests

- bus, top, fastmem, isa, every bench (sd included): **identical** to
  step 34 (the logs' clock / step / pass lines).
- Mutant: `bus_berr` never set in WAIT (a bus error must still reach the
  kernel: the tb's BERR test fails); `dp_fast` loaded from a wrong term.

## Acceptance

Sims identical; a build of this step and one with step 35a's counts on
top, 8 seeds each: most pass and the best 22x ratios are near step 34's
1.638x.

## Fallbacks and stop conditions

- If stage 1 + 2 leave the counts build well above step 34: report (the
  next lever is the k_din / open_row ends, or an extra CCMP clock).
- Any sim difference: stop; the redundancy argument was wrong.

## Log

(the builder writes here)
- Stage 1 as planned (commit 198f1df): the only transition into LATCH is
  WAIT's, on the edge that writes bus_berr, so its 5 clears went;
  dp_fast loads on every DECIDE clock. Sims against step 34: bus, top,
  fastmem, isa, every bench (sd included) **identical**. (No bus error
  test exists in the benches, so the bus_berr mutant could not be run;
  the argument is the state machine's: one way into LATCH.)
- Build, stage 1 alone (seeds 1-8): **8 of 8**, 22x 1.682x (6), 1.688x,
  1.691x, 1.723-1.801x; step 34: 8 of 8, 1.638-1.771x (within the
  run-to-run noise). Step 35a's counts + quarter clock on top (local merge,
  then branch `step35a-on-36`): **7 of 8**, best **1.652x** (seed 8),
  others 1.720-1.791x; on step 34 the same additions gave 1 of 8,
  1.746x. The combined tree's sims pass (bus, top, fastmem, CAL_TEST at
  PERF=0 with +$F010 6995, CAL_DRIFT). Test bitstream: seed 8,
  `bitstreams/step35a_on_36/` on `step35a-on-36`.
- Remaining heads on the combined build: step 32's early-request gate
  (`dp_inc_r` / `dp_bsy2` -> dp_req -> sdram_ctrl open_row / ras_timer)
  and the early-fetch tag compare -> `cnt` (stage 2). The gate is now one
  register, `dp_eok` (commit 628ee2b; sim check dp_eok_bad every clock;
  bus, top, fastmem, isa and every bench identical to step 34).
