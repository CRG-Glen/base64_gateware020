# Step 27: data-cache hits in 4 clocks (a data-read predictor, pairs included)

Status: **planned and building** (29 November 2026). Branch `step27-dpred`,
from `step26c-calls` (26b-26d run on Glen's board, not on `main`). Glen:
"lets try the predictor anyway", after the measurement below showed the
direct way (compare the tag in DECIDE) cannot fit.

## Goal

A data read that hits the data cache steps the CPU in 4 clocks instead of
5 when its address is the predicted one: the last data read's byte address
plus its size (byte 1, word 2, pair 4). Single words and pairs. The same
mechanism as the fetch predictor (step 15), on the data cache's own RAMs.

## Measured first (29 November 2026, step 26c design)

Why not the direct way: kernel -> cache RAM address is up to 14.52 ns
(seed 4; one clock at 12x is 11.63), so the RAM cannot be read a clock
earlier; RAM -> tag register is 8.74 ns and tag register -> step decision
10.3 ns, ~18.5 ns if merged into one clock. Neither fits at any speed.

Predictable hits (sim, `-DDPMEAS`, whole runs):

| bench | single hits | predicted: + size | predicted: + 1 word (step 22) | pair hits | pairs predicted |
| --- | --- | --- | --- | --- | --- |
| c | 1,808 | 746 | 434 | 1,451 | 861 |
| op | 32 | 0 | 0 | 861 | 448 |
| copy | 0 | | | 506 | 503 |
| read | 0 | | | 504 | 503 |
| scatter | 0 | | | 511 | 0 |

"+ size" catches byte loops (a byte at an even address predicts the same
word). Pairs are more than half of it, so pairs are predicted too (step 22
left them out). Expected: bench c about -1.4%, copy -5%, read -8%;
Frontier perhaps 1%.

## Background (tg68_bus.v)

Clock numbering from a step decision at edge T0 (k_clkena set; the kernel
samples at T1 and its registers move): k_step high T0-T1; the RAMs read at
T1 what their address mux gives in T0-T1 (fp_rsel_n low: the predictor's
address); fp_s1 at T2, fp_s2 at T3 = the edge into DECIDE (the RAMs read
k_addr there, 2T from the kernel); DECIDE T3-T4; a step at T4 makes 4
clocks. data_in must be stable 2 clocks before the kernel samples (T5 for
a step at T4): from T3.

- Fetch predictor: fp_a (+ fp_ac) loaded every DECIDE clock of a fetch;
  T2 k_din_fp/fp_tq, k_din_psel; T3 fp_v; DECIDE fp_hit0 -> step().
  fp_bad / fp_kill drop it for any instruction-cache write from T0 to T3.
- Data cache RAMs: even bank at dc_ra_e (step 26c: own mux), odd bank at
  ic_ra (the instruction cache's mux). In the step clock both read fp_a,
  which is useless to the data cache.
- k_long_ack is cleared at k_step (T1) and set by DECIDE's paths;
  step() reads it for k_clkena_lw; it must be stable 2 clocks before the
  kernel samples. So a predicted pair needs its ack set at T3, before
  DECIDE.
- Data-cache writes after a write step at T0: pw_upd lands at T2, pw_upd2
  (pair's second word) at T3: inside the kill window. Prefetch fills can
  land any time but write memory's current word (fast RAM's only writer
  is the CPU), so a predicted copy taken before stays right.

## The change, in order

1. `DPRED` parameter, `` `DPRED_DEFAULT `` (1).
2. Prediction registers, loaded every DECIDE clock of a data read
   (`dec_r && k_bs == 2'b10 && k_nwr`), from nxt = k_addr + size (size 4
   if the cache would take the pair: DP32_ACK, k_long_cand, the 26c rule;
   2 for a word; 1 for a byte): dp_a = nxt[31:1], dp_a1 = dp_a + 1, the
   RAM rows dp_ro = nxt row, dp_re = nxt row + nxt[1], tags dp_t1 =
   tag_of(dp_a), dp_t2 = tag_of(dp_a1), dp_pok = the pair rule for dp_a;
   dp_v1 = dp_v2 = 0.
3. RAM address: the data cache gets its own odd-bank mux (dc_ra_o); in
   the step clock (dp_rsel, its own register, another polarity from
   fp_rsel_n so yosys keeps both) both banks read dp_ro / dp_re.
4. T2 (fp_s1): k_din_q1 = the word at dp_a (dp_a[1] ? odd : even),
   k_din_q2 = the word at dp_a + 1 (the other bank), their tags
   dp_tq1 / dp_tq2; k_din_psel as for the fetch predictor.
5. T3 (fp_s2): dp_v1 = dp_tq1 == dp_t1 && !dp_kill; dp_v2 = dp_v1 &&
   dp_tq2 == dp_t2 && dp_pok. dp_bad = dc_we && dc_wa is dp_a's or
   dp_a1's entry; dp_kill as fp_kill. And **k_lap** (a predicted pair's
   ack, its own register, cleared at k_step): set at T3 when the kernel
   offers the pair at dp_a (k_long_cand, k_bs 10, read, the address
   compare, the pair rule) and both words are valid: a kernel -> k_lap
   path of 2T (check_timing class, as kernel -> cache RAM).
6. The kernel's long_ack = k_long_ack | k_lap (step() too). data_in: in
   k_dat, where k_din_psel picks k_din_fp, pick by the kernel's bus
   state: k_bs[1] ? (ack ? k_din_q2 : k_din_q1) : k_din_fp (k_bs -> mux
   -> kernel: 4T). data_in_hi: k_din_q1 when neither k_din_sel nor
   k_din_hsel.
7. DECIDE, data branch, before k_pf_ok: dp_hit0 = DPRED && dc_on &&
   k_bs == 10 && read && (k_fast || k_rom) && k_addr[31:1] == dp_a &&
   (k_lap ? dp_v2 : dp_v1) && the kernel did not offer an acceptable
   pair without k_lap (a pair whose second word is not valid goes the
   normal way); then bus_free && cnt_ok -> step(). Every DECIDE clock
   that does not step this way clears k_lap (>= 2 clocks before any
   other step).

## Tests

- Sim check `dp_chk_bad` (as fp_chk_bad): on every predicted read, the
  RAMs' own read of k_addr on the edge into DECIDE shows the same tags
  and words; the benches fail if not 0. The shadow-memory check in
  tb_top covers every word the kernel gets.
- isa (1,830 cases, 0 differ), bus, top, fastmem, bench sd, every bench.
- test_top.s: sequential long, word and byte reads from cached fast RAM
  (predicted), a write to the predicted word just before its read (must
  see the new value), a pair at 2 mod 4, a predicted address that alias-
  evicts.
- Mutants: no dp_kill (stale data after a write); q1/q2 swapped; k_lap
  without the address compare.
- Counter: predicted data reads in tb_top's step report; > 0 with DPRED,
  0 with DPRED=0.

## Numbers that must not move

bench c only down; coff, chip, wrchip, wrfast, wrmix, sd unchanged (no
data-cache hits there); isa 0 differ.

## Acceptance

Sims pass; a 12x seed passes timing with pins (patched nextpnr, 8 seeds,
more if none); 22x ratio no worse than ~1.66x; Glen's usual set plus the
Frontier CPU timedemo several times at 22x.

## Fallbacks and stop conditions

- If k_lap's 2T path or the second odd-bank mux fails timing on every
  seed: drop pairs from the prediction (singles only, no k_lap: about
  half the gain), report.
- Stop on any stale-data report or dp_chk_bad.

## Log

(the builder writes here)
- Built as planned, with one change: the predicted pair's ack is its own
  register, `k_long_ack_p`, and the kernel gets `k_lack = k_long_ack |
  k_long_ack_p` (tb assertions that mean the kernel's long_ack use
  k_lack). In DECIDE a predicted pair needs registers only (k_long_ack_p
  holds every kernel condition from T3); a predicted single word
  compares the address there, as the fetch predictor does.
- Kernel output arrival on seed 4 of 26c (for the T3 load): bus state
  <= 12.8 ns, read/write 6.5, pair offer with the fast RAM decode ~15
  (2T budget 23.26 ns at 12x).
- Sims: bench c 57,972 -> **57,012 (-1.66%)**, 746 single and 861 pair
  reads predicted (exactly the -DDPMEAS count); read 6,204 -> 5,952
  (-4.1%); op 18,480 -> 18,240 (-1.3%); copy 9,372 (write-bound,
  unchanged); coff, scatter, readoff, chip, wrchip, wrfast, wrmix, sd
  unchanged. isa 0 of 1,830 differ (the isa bench has no fast RAM, so no
  predictions there). bus, top, fastmem, PERF=0 fastmem PASS;
  `DPRED_DEFAULT=0` gives 57,972 again. dp_chk_bad 0 everywhere.
- test_top.s (82DC-82F4): predicted pairs (sum), a long and a word
  written just before they are read, a byte loop, a pair at 2 mod 4, the
  predicted entry evicted 8 KB up between prediction and read: all PASS.
- Mutants: banks swapped (fastmem: stale data), no address compare
  (stale data), k_long_ack_p loaded a clock early (the new tb assertion).
  **No kill (dp_kill / dp_bad removed): not caught.** Traced: the kernel
  always fetches between a write and its next data read (the next
  instruction's words), and each fetch step re-reads the prediction
  after the write's cache update has landed (T2 / T3 of the write's
  step). So the window the kill covers is not reached by any program in
  the benches; the kill stays as the fetch predictor's does, as defence.
- check_timing.py: k_long_ack_p in the CRAM endpoint class (kernel ->
  it SETTLE-1), with the tb assertion that it only rises on the fp_s2
  edge.
- **Build 1 (patched nextpnr, seeds 1-8): 0 of 8 pass**, -0.48 to
  -2.22 ns 1T (adapter ctrl -> logic: dp_a -> the single-word address
  compare -> dp_go in front of DECIDE's whole data branch, into eRWn /
  dp_fast / fc), kernel -> k_long_ack_p 23.4-25.0 ns against 2T (23.26:
  the address ~15 ns, then the 31-bit compare and the pair logic). Pins
  fine (3.00-3.30 / 1.76-1.99). Restructured (rule 3):
  - dp_am (k_addr == dp_a) and dp_sgo (a single-word read, dp_a's word
    valid) registered at T3 like k_long_ack_p; k_long_ack_p no longer
    has the address compare (it reaches the kernel only through a step,
    which needs dp_am; DECIDE clears it otherwise, >= 2 clocks before
    any other step). DECIDE: dp_go = dp_am && (k_long_ack_p || dp_sgo),
    registers only.
  - Tried dropping the fast RAM / ROM decode too: tb_tg68_bus then
    predicted 638 reads it had not before (the data cache fills on
    ic_ok, icache_win, which is not k_look's window), so it stays.
  - check_timing CRAM class: k_long_ack_p, dp_am, dp_sgo; tb asserts all
    three move only on the fp_s2 edge. Mutant dp_am = 1: fastmem stale
    data. Sims unchanged (bench c 57,012, isa 0 differ, all PASS).
- **Build 2 (seeds 1-8): 8 of 8 PASS** at 12x, pins included (worst 1T
  +0.15 to +0.77 ns; pins 2.99-3.55 / 1.85-2.04). 22x ratio 1.695x (seed
  2) to 1.791x: worse than 26c's 1.610x and v2.1's proven 1.662x. What
  sets it: adapter ctrl -> logic 1T (~10.85 ns at 12x): on seed 2 from
  dp_am through DECIDE's data branch to k_long_ack; on seeds 4 and 8 the
  older CCMP paths (cc_want_k -> dp_fast / k_berr), at the same delay.
  DECIDE is about 1 ns deeper on every seed. Seeds 9-24 building.
- **Seeds 9-24: 16 of 16 PASS** (24 of 24 in all). 22x ratio 1.624x
  (seed 11) to 1.801x; seed 11: worst 1T +1.22 ns, 1.182x / 1.477x /
  1.624x, pins 3.11 / 1.99. Glen: test it. Test bitstream: seed 11,
  `bitstreams/step27_dpred/`.
- **Glen, hardware (seed 11, step27_dpred), 3 December 2026:** boots;
  caches on, against step26c_pairs: SysInfo 11665 / 15567 / 19476 /
  21433 (+1.1 to +1.2%), AIBB MemTest 17.18 / 22.01 / 27.42 / 30.11 MB/s
  (+2.9 to +4.2%), xSysInfo 20499 / 27415 / 34138 / 37338 (+2.1 to
  +3.3%), Frontier CPU timedemo 36.2 / 47.8 / 60.0 / 65.7 fps (+0.3 to
  +0.7%), Frontier timedemo 29.1 / 33.2 / 36.0 / 36.9 (same), SD 2.0 /
  2.2 / 2.7 / 3.0 MB/s. Caches off (the predictor is off with the
  caches): SysInfo 4948 / 6414 / 8153 / 8114, AIBB 8.14 / 10.19 / 13.17
  / 13.86, xSysInfo 9673 / 12637 / 15253 / 17224 (noise as before).
- **At 22x the LED went pink/white during the run** (red on: ph_slip)
  while the Amiga kept running (several Frontier CPU timedemo rounds).
  `speed`: $F716 = aligner slipped (bit 15), both 7M samples moved since
  the calibration (14, 13), the rising sample in use (12) after one
  automatic swap (n_swap 1). exp-22x after its 22x run: both samples
  moved, no slip, falling in use. This is the 7 MHz capture
  (top level: s_7m_fall / s_7m_rise, the aligner), which step 27 does
  not touch; the pin -> sampler data path is ~1.0-1.3 ns on every kept
  SDF (seeds 2, 11, 28), so the sample point is set by the clock path
  (mux, PLL phase), not the routing of this build.
