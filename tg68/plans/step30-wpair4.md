# Step 30: pair writes in 4 clocks

Status: **built, timing build running** (3 December 2026). Branch
`step30-wpair4`, from `step29-calls` (step 27 + the step 28 / 29 probes).
Glen chose it from step 29's findings ("Build A").

## Goal

A 32-bit pair write to fast RAM (pushes, movem, move.l to memory) steps
the CPU at DECIDE in 4 clocks, as WR4's single words do, instead of in
FINISH (5).

## Background

- Posted write (tg68_bus.v, DECIDE, data branch, `k_fast && !k_nwr`):
  `dp_req`, `k_long_ack <= k_wpair`, `pw_upd`; WR4 steps a single word at
  once, a pair goes to FINISH because its `k_long_ack` is set on that
  DECIDE edge and must be 2 clocks old when the kernel samples.
- Step 27 loads registers from the kernel's outputs on the T3 edge (two
  clocks after the kernel moved; check_timing class R, tb-asserted).
- Measured (step 29): bench c 755 pair writes, each 5 clocks.

## The change

1. `WPA4` (`` `WPA4_DEFAULT `` 1). `k_long_ack_w`, loaded at T3 (fp_s2):
   a write (`k_bs` 11, `!k_nwr`) to fast RAM (`k_fast`) that is a pair
   (`k_wpair`); cleared at k_step. The kernel's long_ack is now
   `k_lack = k_long_ack | k_long_ack_p | k_long_ack_w`.
2. DECIDE: the posted-write path steps when `!k_wpair || k_long_ack_w`
   (and sets `k_long_ack` only when k_long_ack_w is not set); the
   predictor's select stays as for WR4. For a write the posting needs
   only registers (`bus_free`, `ack_idle`, `!dp_busy`, `cnt_ok`): any
   DECIDE clock where they do not all hold clears k_long_ack_w (the pair
   then goes the FINISH way, its ack set at DECIDE as before).
3. **A hazard the first version hit** (fastmem: stale code in the "mc
   pair" test): pw_upd is set on the step edge, so the pair's second word
   (pw_upd2) lands on the next DECIDE edge, where the RAMs read the
   lookup's row and return the old entry (FINISH had kept it a clock
   earlier). `pw2_land` (pw_upd2 two clocks on) makes a cache lookup in
   that DECIDE clock wait one clock (the RAMs read again); the
   predictors were already covered (fp_bad, dp_bad).
4. check_timing: k_long_ack_w in the class-R list (kernel -> it 2T); the
   tb assertion covers it (moves only on the fp_s2 edge).

## Log

- Sims: bench c 57,012 -> **56,568 (-0.78%)** (56,436 without the
  lookup wait, which costs 132), copy 9,372 -> 9,192 (-1.9%), op 18,240
  -> 18,156; at 20x 34,248, at 22x 31,200. coff, read, scatter, readoff,
  chip, wrchip, wrfast, wrmix, sd unchanged; isa 0 of 1,830 differ;
  bus, top, fastmem, PERF=0 fastmem PASS. `WPA4_DEFAULT=0`: 57,012.
- Mutants: no lookup wait (fastmem: stale code, "mc pair"), the ack
  without the pair rule (long_ack without long_cand), the ack loaded on
  fp_s1 (the T3 assertion): all FAIL.
- **Build (patched nextpnr, seeds 1-8): 8 of 8 PASS.** Seed 1: worst 1T
  +1.59 ns, 22x **1.567x** (the lowest yet; step 27 1.624x); others
  1.623-1.727x. Test bitstream: seed 1, `bitstreams/step30_wpair4/`.
- **Glen, hardware (seed 1, step30_wpair4), 12x and 22x:** stable,
  several 22x runs. Against step 27, caches on: AIBB MemTest 17.88 /
  31.27 MB/s (**+4.1% / +3.9%**), xSysInfo 20711 / 37701 (+1.0%),
  SysInfo 11672 / 21435 (same), Frontier timedemo 29.1 / 37.0, Frontier
  CPU 36.2 / 65.7 fps (same); fast RAM 23.78 / 40.45 MB/s; SD 2.0 / 3.0.
  Caches off: SysInfo 4867 / 8115, AIBB 8.31 / 13.86, xSysInfo 9755 /
  17173 (as before).
