# Step 31: jump-target fetches in 4 clocks (an early fetch lookup)

Status: **planned** (3 December 2026), measurement done. Branch
`step31-early-fetch`, from `step30-wpair4`. Glen: "while I test that,
start planning option B" (step 29's option B).

## Goal

A fetch the fetch predictor did not predict (the first fetch after a
taken branch, jsr, rts, jmp, an exception: anything non-sequential) and
that hits the instruction cache steps the CPU in 4 clocks instead of 5.

## Measured first

- step 29 (`-DJUMPMEAS`): bench c has 986 non-sequential fetches in 5+
  clocks: taken bra/bcc 770, jsr 109, rts 109.
- Where the address comes from (TG68KdotC_Kernel.vhd, the address
  process): `addr_out = memaddr_reg + memaddr_delta`, `memaddr_delta =
  memaddr_delta_rega + memaddr_delta_regb`: two 32-bit adders after
  registers loaded on the kernel step (`memaddr_delta_rega` <= br_tgt_c,
  TG68_PC_add, addr for ea_to_pc, ...). For a fetch `use_base` is 0
  (memaddr_reg 0) and `memaddr_delta_regb` 0, so the fetch address IS the
  register `memaddr_delta_rega`, valid about a nanosecond after the step,
  where the adders make addr_out final only after up to 14.5 ns (step 27).
- `-DEARLYMEAS` (tb_top, bench c, timed pass): at every fetch, is
  memaddr_delta_rega one clock after the kernel moved (fp_s1) the address
  the fetch used? **Predicted fetches 8,157: right in 8,157. Not
  predicted 1,097: right in 1,097, of which 942 are cache hits in 5
  clocks (right in 942).** Expected: up to **942 clocks, -1.7% of bench
  c** (56,568 -> ~55,630); more on branchy code. (Hardware gains have
  been 0.4-0.9x of the sim's.)

## Background (tg68_bus.v)

Clock numbering as step 27: step() at T0 (k_clkena), the kernel's
registers move at T1; the RAMs read at T1 what the mux gives in T0-T1
(fp_rsel_n: the fetch predictor's fp_a); fp_s1 high T1-T2, fp_s2 T2-T3;
DECIDE T3-T4, its RAM read at T3 from k_addr (2T from the kernel: class
R); CCMP T4-T5. The fetch predictor: fp_a / fp_ac (last fetch + 1 or 2),
k_din_fp / fp_tq at T2, fp_v at T3, `fp_hit0` in DECIDE (k_addr ==
fp_ac). Its word reaches the kernel through k_din_psel (set at T2) and
k_dat's mux (`k_bs[1] ? predicted data : k_din_fp`, step 27).

## The change, in order

1. **Kernel change 8** (marked `-- Base64 change 8`): a new output
   `addr_early` = `memaddr_delta_rega` (a register, no logic). Wrapper
   tg68_020.vhd: the port. Regenerate tg68_020_b1.v (check "wrote rtl"
   before copying, as for 26c). isa must still give 0 differ.
2. **The early read** (adapter): the instruction cache's row mux gets a
   third source: in the clock T1-T2 (a select register like fp_rsel_n,
   own polarity / power-on value so yosys keeps it, `ef_rsel`), `ic_ra =
   addr_early[IC_AW:2]`; the RAMs read it at T2. Also at T2: `ef_a <=
   addr_early[31:1]`, `ef_t <= tag_of(addr_early)` (kernel register ->
   adapter register in 1T: see 6).
3. **T3 (fp_s2)**: `k_din_ef <= ef_a[1] ? ic_dq_o : ic_dq_e`, `ef_tq <=`
   its tag (RAM -> register 1T, as fp_tq); `ef_sel <= (ef_a != fp_a)` (a
   jump: the predictor's address is not the real one); `ef_am <= (k_addr
   == ef_a)` (kernel 2T, class R, as dp_am); `ef_kill` as fp_kill over
   T1-T3 (`ic_we` to ef_a's entry, from the step on).
4. **The word**: k_dat's fetch input becomes `ef_sel ? k_din_ef :
   k_din_fp` under k_din_psel (ef_sel and k_din_ef set at T3, two clocks
   before the earliest sample at T5).
5. **DECIDE, fetch branch**: `ef_hit0 = EFETCH && ef_sel && ef_am &&
   (ef_tq == ef_t) && !ef_kill && ic_on && k_bs == 2'b00 && !k_skip &&
   !k_pcand` (the tag compare from registers, as CCMP's; pairs left to
   the normal lookup, as the fetch predictor does); `fp_hit0` gains
   `!ef_sel` (when the real address differs from fp_a, fp_a cannot be
   it). `if (fp_hit0 || ef_hit0) { if (bus_free && cnt_ok) step(); }`.
   The fetch predictor then follows (fp_a <= this fetch + 1, as now).
6. **check_timing.py**: `cpu.core.cpu.memaddr_delta_rega` gets a start
   class of its own: to the cache RAMs and to ef_a / ef_t 1T (read one
   clock after it moves), to everything else as any kernel register
   (its adder paths to addr_out are 3T). tb assertions: ef_a / ef_t load
   only on the fp_s1 edge; the RAM read with addr_early happens only in
   the T1-T2 clock; ef_am / ef_sel only on the fp_s2 edge (as step 27's).

## Tests

- `ef_chk_bad` (as fp_chk_bad): on every early-hit step, the RAMs' own
  read of k_addr on the edge into DECIDE shows the same tag and word.
- tb_top: the early word 2 clocks old at the sample and equal to the
  shadow memory (chk_word), as for predicted fetches.
- isa 0 differ; bus, top, fastmem, every bench, bench sd; PERF=0.
- test_top.s: a jump into code just written (self-modifying: the drop
  must reach ef_kill), a jump to an uncached target (normal path), a
  jump to cached Chip RAM code and ROM code, jsr / rts / jmp chains.
- Mutants: ef_kill removed (stale code after a store just before the
  jump), ef_sel inverted, ef_am forced 1, the read a clock late.
- Counter: early-hit fetches in tb_top's report; 0 with EFETCH=0.

## Numbers that must not move

bench c only down (expected ~55,630); coff, chip, wrchip, wrfast, wrmix,
sd unchanged; predicted fetches (8,157) unchanged.

## Acceptance

Sims pass; 8 seeds (patched nextpnr) with some passing at 12x, pins
included; 22x ratio no worse than ~1.62x (step 27's tested seed) unless
Glen accepts more; Glen's usual set.

## Fallbacks and stop conditions

- If the new RAM mux input or ef_hit0 in the step decision fails 1T on
  several seeds: register the tag compare at T3 from the RAM output
  (RAM -> compare -> register, ~10.5 ns: measure first) or drop the
  `ef_sel` gate from fp_hit0; report before trying anything wider.
- Stop on any stale-code report or ef_chk_bad.
- If a measurement shows addr_early is not the fetch address in some
  case (exceptions, interrupts, Chip RAM code): ef_am already guards
  correctness; report the cost.

## Log

(the builder writes here)
- **Built as planned** (kernel change 8: `addr_early` = memaddr_delta_rega;
  the netlist regenerated). Two details: ef_hit0 has no live write check
  (ef_kill covers writes landing T2-T3; one on the DECIDE edge can only
  be a fill), and tb_top's stability check for k_din_ef is "not in the
  clock before the sample" (loaded at T3, sampled at T5: the adapter ->
  kernel class's 2 clocks, as k_din_ce and the T3 ack registers); the
  first run used the fetch predictor's stricter check (T2) and failed
  with the right words.
- Sims: bench c 56,568 -> **55,464 (-1.95%)**, 2,300 early fetches; read
  5,952 -> 5,700 (-4.2%), copy 9,192 -> 8,844 (-3.8%), op 18,156 ->
  18,096, scatter 3,744 -> 3,684, wrfast 6,732 -> 6,672; at 20x 33,588,
  at 22x 30,552; coff, readoff, chip, wrchip, wrmix, sd unchanged. isa 0
  of 1,830 differ; bus, top, fastmem, PERF=0, CAL_TEST PASS;
  `EFETCH_DEFAULT=0` gives 56,568.
- test_top.s 82F8 / 82FC: code rewritten (a pair, a word) and jumped to
  at once: PASS.
- Mutants: k_dat without ef_sel (wrong words), the read a clock late (the
  ef_rsel assertion), no tag check (wrong results): FAIL as they should.
  **Not caught: no ef_kill, and ef_am forced to 1.** The core always
  fetches other words between a store and a jump to it, and the early
  address was the fetch's address on every fetch in every bench
  (exceptions and interrupts included): both stay as defences, as
  dp_kill (step 27) does.
- check_timing.py: a row "early fetch addr -> icache (1T)": the paths
  from memaddr_delta_rega that use no carry-chain cell (the adders) into
  the cache RAMs and ef_a / ef_t / ef_kill, at 1T (the generic table
  cannot separate them from the 2T adder path at the RAM pins). FAILs if
  the registers are not found by name.
- **Build 1 (seeds 1-8): 0 of 8**, all on adapter ctrl -> kernel 1T,
  -4.1 to -5.8 ns: `ef_sel` -> k_dat -> the kernel (15.7 ns). It selects
  the word on data_in exactly as k_din_psel does and changes only on the
  fp_s2 edge (tb-asserted), but its name put it in the adapter-control
  class (1T). Renamed `k_din_esel` (KIN: adapter -> kernel, 2T, 23.3 ns).
  A mutant loading it in DECIDE fails the tb stability check ("changed 0
  clocks before"), so the assertion proves the budget. The new early-
  address row passed on all 8 seeds: 8.0-9.3 ns against 1T (11.63).
- **Build 2 (k_din_esel): 8 of 8 PASS** (worst 1T +0.46 to +0.90 ns),
  but 22x 1.674-1.743x: the limit is icache RAM -> k_din_ce, 10.72 ns
  (step 30: 9.81): the early word's bank mux was merged with k_din_ce's
  and loaded the RAM outputs. Restructured: one register per bank for
  the early word and tag (k_din_ef_e / _o, ef_tq_e / _o, straight from
  the RAM, as step 7's k_din_ce / co), the bank picked after them: in
  k_dat by k_din_eb (ef_a[1], its own k_din_* register: adapter ->
  kernel, loaded on the fp_s1 edge), in ef_hit0's compare by ef_a[1].
  Sims unchanged (bench c 55,464, read 5,700, copy 8,844; isa 0 differ;
  bus, top, fastmem PASS).
- **Build 3 (both split): worse, 3 of 8 pass, 22x 1.771x at best.** The
  tag's bank mux moved into ef_hit0's compare (the step decision), and
  yosys merged k_din_eb with ef_a[1], so those paths (13.3 ns) also got
  the adapter -> kernel class. Build 4: the data stays split
  (k_din_ef_e / _o, picked by k_din_eb_n, stored inverted so it is not
  merged), the tag goes back to one register with its mux in front, as
  in build 2. Sims unchanged (bench c 55,464, isa 0 differ).
- **Build 4 (data split, tag single, k_din_eb_n): 0 of 8**, all on
  kernel -> cache RAM (class R): kernel -> k_long_ack_p (step 27's T3
  pair ack) 25.3-25.7 ns against 2T: that netlist placed step 27's path
  badly. Builds 3 and 4 both worse than build 2; the branch's RTL goes
  back to build 2's (commit 21be723).
- **Glen: test build 2 ("might be too much of a stretch").** Seed 8
  rebuilt from 21be723 in a worktree: byte-identical timing (+0.90 ns,
  1.217x / 1.522x / 1.674x). Test bitstream: `bitstreams/step31_early_fetch/`.
- **Glen, hardware (build 2 seed 8, step31_early_fetch), 12x and 22x:**
  stable, the LED unchanged after the 22x runs (no 7 MHz slip). Against
  step 30, caches on: SysInfo 11947 / 21943 (**+2.4%**, 22.90 MIPS at
  22x), xSysInfo 21233 / 38713 (+2.5 / +2.7%), Frontier CPU 36.8 / 66.7
  fps (+1.7 / +1.5%), Frontier 29.3 / 37.1, AIBB 17.94 / 31.38 MB/s;
  fast RAM 23.79 / 40.37, SD 2.0 / 3.0. Caches off: SysInfo 4865 / 8113,
  AIBB 8.14 / 13.56, xSysInfo 9475 / 17155 (as before). **1.674x at 22x
  has now run** (was 1.66x).
