# Step 34: shorter heads for the step decision (seed-independent timing)

Status: **done: runs on Glen's board at 22x** (6 December 2026). Glen: "Do the pinned
placement step first", then, after pinning was measured and did not do
it, "Restructure". Branch `step34-decide`, from `step32-sdram-req`; step
33 (the 7 MHz delay sweep) then goes on top.

## Goal

The adapter's 1T paths into the step decision pass on most seeds and
score at 22x at or below step 32's best (1.623x), so a change elsewhere
(step 33's sweep) no longer costs the 22x margin. The cycle behaviour does
not change: every bench gives the same clock counts.

## Why (measured, details in the log below)

- Step 33 only added slow control logic in the top level, yet its build
  fell from step 32's 30 of 32 seeds passing (best 22x 1.623x) to 19 of
  32 (1.698x). Same toolchain (step 32 re-routes to its old results).
  Synthesis re-optimises the flattened design, so any change moves the
  placement, and the adapter's deepest 1T paths have no margin to spare.
- Pinning the cache RAMs, then also 614 adapter registers, at step 32
  seed 21's sites: pass rate up (6 of 8), 22x margin not (1.710x). The
  paths are deep, not just long in wire.
- Over step 33's 32 seeds, 118 paths within 0.3 ns of failing start at
  `ic_on_r` (68), `ef_a` / `ef_tq` (24+) and `cc_want_k`, and run 4 to 12
  cells into `dp_fast`, `bus_berr`, `k_din`, `core_fc`, `q`, `cnt`:
  - `ic_on_r` -> the fetch-hit terms (`fp_hit0`, `ef_hit0`) -> `k_skip`
    -> four levels of DECIDE's next-state mux -> `pf_valid` -> ends;
  - `ef_a` / `ef_tq` -> `ef_hit0`'s tag compare (`ef_tq == ef_t`) and
    AND -> the same tree;
  - `cc_want_k` -> CCMP's tag compare (`ic_qt_e/o == cc_want_k`, 14
    bits) -> the hit -> `dp_spec`, `pw_upd`, `q`, `bus_berr`, `cnt`.

## The change, in order

Each item moves logic that only depends on registers or on settled
kernel outputs to the clock before, where it has room; the value the
decision sees is the same in every clock (sim checks below).

1. **CCMP's tag compare registered at the DECIDE edge.** `cc_he_r` /
   `cc_ho_r` are loaded every clock with
   `((k_bs == 0) ? ic_tq_x : dc_tq_x) == want(k_addr)`, the same two
   values `ic_qt_x` and `cc_want_k` load today; `cc_hit_e/o` become these
   registers. `ic_qt_e/o` go (no other use); `cc_want_k` stays for the
   sim check (`cc_bad`), or goes if yosys keeps it. Class: from the RAM,
   1T (as `ic_qt` today, plus the compare); from the kernel's address,
   kernel -> logic (3T).
2. **The early-fetch hit's register terms folded at T3 (fp_s2).**
   `ef_ok` <= the values `k_din_esel`, `ef_am`, `ef_tq == ef_t`
   (compare on `ef_tq`'s input), `!ef_kill` (with the T3-edge `ef_bad2`
   term) and `ic_on` load on that edge. `ef_hit0` = `ef_ok` and the
   kernel terms (`k_bs`, `k_skip`, `k_pcand`). `ic_on` a clock early is
   safe for the same reason as `cc_on_k` (step 14): every flush trigger
   and CACR change is >= SETTLE clocks before a DECIDE, and at the end of
   a flush sweep the early value can only say "off" (a miss, never a
   false hit).
3. **The fetch predictor's register terms likewise** (`fp_v`, `ic_on`,
   `!k_din_esel` into `fp_ok`), if 1 and 2 leave `fp_hit0` on the worst
   paths: wherever `fp_v` is written, `fp_ok` is written with it.
4. Measure (8 seeds), then step 33 merged on top and measured again.

## Tests

- bus, top, fastmem, isa, every bench: **identical clock counts and
  step counts** to step 32 (pure retiming); `bench sd`.
- Sim checks (tb, every DECIDE / CCMP): the registered hit equals the old
  expression computed from the old registers (`cc_he_r == (ic_qt_e ==
  cc_want_k)` etc., kept in the tb as shadow registers), `ef_hit0` and
  `fp_hit0` equal the old ones except where the early `ic_on` says off
  (counted, must be a miss).
- Mutants: the compare's `k_bs` mux on the wrong kind (dc for a fetch),
  `ef_ok` without `ef_kill`, `ic_on` taken a clock late at a flush end
  (the shadow check must fire).

## Numbers that must not move

Every bench's clock and step counts (step 32's).

## Acceptance

Sims and checks pass; a build where most seeds pass and the best 22x
ratio is at or below step 32's 1.623x; then step 33 on top keeps it
(within ~0.03x). Glen runs the combined build.

## Fallbacks and stop conditions

- If the three items leave the worst paths where they are (another head
  takes over, e.g. `dp_req_i`): measure, add that head the same way, and
  report if the margin still does not come back.
- If the registered compare does not match the old one in any clock:
  stop (the RAM read timing is not what the comments say).

## Log

- Reference, step 33 unpinned, seeds 1-8: 3 of 8 PASS, best 22x
  1.729x (1.698x over 32 seeds). With the sweep compiled out
  (`DLY7M_DEFAULT=0`, the same commit): 6 of 8 PASS, best 1.730x
  (1.73-1.77x); step 32 on the same seeds: 6 of 8, best 1.671x. So
  the sweep logic costs some pass rate, and the rest of the change
  costs the 22x margin even without it.
- Trial 1: the 16 cache RAM blocks fixed at step 32 seed 21's sites
  (`--pre-pack` hook setting `BEL`), seeds 1-6: **0 of 5** done passed
  (1, 2, 3, 4, 6 FAIL; stopped). Worse than unpinned: with the RAMs
  held, the worst paths became the deep DECIDE logic (`ic_on_r` -> 8
  LUTs -> `dp_fast`, `cc_want_k` -> 7 -> `q`).
- Trial 2: the RAMs and 614 of the adapter's 873 flip-flops fixed at
  seed 21's sites (815 have the same names in step 33's netlist; 201
  fed straight by a carry cell sit in carry clusters and cannot be
  fixed alone), seeds 1-8: **6 of 8 PASS, best 22x 1.710x** (3 1.710x,
  5 1.720x, 8 1.721x; 1, 4, 7 pass by +0.03-0.05 ns). Pass rate up, 22x
  margin not: step 32's 1.62-1.67x does not come back.
- Near-failing paths over step 33's 32 seeds (slack under +0.3 ns, 118
  paths): starts `ic_on_r` 68, `ef_a` 24, `dp_req_i` 17; ends
  `bus_berr` 34, `k_din` 21, `dp_fast` 20, SDRAM `open_row` 16, `core_fc`
  14; 4 to 12 cells per path. `ic_on_r` (cache on, cleared through every
  flush, so it changes on any clock) is the head of DECIDE: `k_look`,
  `fp_hit0`, the early-fetch hit, `cc_on_k`.
- **Conclusion: pinning does not meet the goal.** The paths are deep
  logic from DECIDE's head; placement can shorten their wires, not
  their depth. Stopped and reported to Glen with the structural option
  (rule 3): take `ic_on` (and the early-fetch / `dp_req_i` terms) out of
  DECIDE's head by folding them into registers a clock earlier.
- **Build 1 (items 1 and 2 as planned): stopped after seed 1, -3.01 ns.**
  Item 1's registered compare puts the RAM's tag output, the kind mux and
  a 14-bit compare in one clock: RAM -> 5 cells -> `cc_ho_r` 14.63 ns. The
  cache RAM's output is slow (RAM -> 1 LUT -> `fp_tq` is already 11.1 ns
  on that seed), which is why the design registers it straight away.
  Item 2's tag compare on the T3 edge is the same case. Item 1 reverted;
  item 2 keeps the tag compare in DECIDE (register to register).
- **As built** (commit 7d5af0f): `ef_ok` = `k_din_esel`, `ef_am`, `ic_on`
  on the T3 edge; `ef_hit0` = `ef_ok`, `ef_tq == ef_t`, `!ef_kill`, the
  kernel terms. `fp_ok` = `fp_v`, `ic_on` and not a jump, written wherever
  `fp_v` is (T3 set, cache-write clear, DECIDE reload clear, reset);
  `fp_hit0` = `fp_ok` and the kernel terms. check_timing: `ef_am` and
  `ef_ok` in class R (2T from the kernel). tb: `ef_ok` changes only on the
  T3 edge; `ef_ok_bad` / `fp_ok_bad` compare the folded hits with the old
  expressions in every DECIDE.
- Sims against step 32 (same commands, each log's clock / step / pass
  lines): bus, top, fastmem, isa, bench c, copy, read, scatter, readoff,
  chip, wrfast, wrmix, op, sd all **identical**. Hits refused by the early
  cache-on sample: 0 in every run.
- Mutants (top, fastmem): `fp_ok` not cleared on a cache write: caught
  (fastmem: stale code at 08007036); `fp_ok` without `ic_on`: caught
  (fp_ok_bad 2); `fp_ok` without "not a jump", `ef_ok` without `ef_am`:
  not caught, as expected: both only matter if the early-fetch address
  differs from the fetch's, which step 31 never saw (9,254 of 9,254);
  kept as defences, as step 27's kill term.
- **Build 2 (seeds 1-8): 8 of 8 PASS** (step 32: 6 of 8). 22x ratios
  1.638x (seed 7, +1.13 ns at 12x), 1.652x, 1.660x, 1.677x, 1.679x,
  1.757-1.771x; step 32 on seeds 1-8: best 1.671x.


- Step 33 on top (`step33b-7m-delay`): 32 of 32 seeds, seed 31 1.613x;
  crashed at 22x on hardware, traced to step 33's DELAYF (see that plan).
- **Glen, hardware, 6 December 2026: D1 (`bitstreams/step34_decide/`,
  seed 7, 1.638x) runs at 22x**: benchmarks, the Frontier CPU timedemo 5
  times; `speed` at 22x $0716 / $0101 (falling, one automatic swap on the
  switch, no slip), as step 32. D2 (step 33b without the DELAYF, 1.680x)
  runs the same. Step 33b's 12x / 16x / 20x benchmarks (the same CPU):
  SysInfo 11942 / 15742 / 19936, caches off 5898 / 6665 / 8211; AIBB
  19.08 / 23.92 / 29.83, off 8.69 / 11.07 / 14.08; xSysInfo 21373 /
  28379 / 35308; Frontier CPU 37.3 / 49.3 / 61.9 fps; SD 2.0 / 2.2 / 2.7
  MB/s.

