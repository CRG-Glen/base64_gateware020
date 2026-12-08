# Step 26c: 32-bit pairs at word-aligned addresses

Status: **planned** (28 November 2026). Branch `step26c-calls` (to be
renamed in the log: the work is word-aligned pairs, not calls), from
`step26b-branch`. Planned and built by the same model.

## Why (measured)

bench c, step 26b core, `-DOPHIST` (tb_top: every long data access at
its step, by k_addr[1]): **831 long accesses at addresses 0 mod 4, all
done as one-step pairs; 663 at 2 mod 4, each done as two word steps.**
gcc for m68k aligns long / pointers to 2 bytes, and so do many AmigaOS
structures, so this is not bench-specific. One step saved per access:
~663 x 4.5 clocks = ~3,000 of 60,792, **~5% of bench c**. The top
instructions affected: move.l (a1),d1 (144, 3 steps), move.l d1,(a1)+
(144, 3), move.l (a1)+,(a0)+ (84, 5), move.l d3,(a2,d0.w) (36, 5).

Calls were the first candidate and were looked at: `rts` is at its
minimum (decode, read the return address, fetch it: 3 steps); `jsr`
wastes 1-2 steps because the target EA and the push go through the same
address adder (a second adder in the kernel: later, if at all).

## Background

- Kernel: `cand` (TG68KdotC_Kernel.vhd) offers a pair (`long_cand`) for
  a long data access with `memmask "100001"` (`longaktion`, set for
  every long read / write) only when `addr(1 downto 0)="00"`. The pair
  path (`long_ack`, `data_in_hi` = the first word, `data_in` the second,
  `addr_p2`, `read_pair`, `l1`) does not otherwise look at alignment.
- Adapter (tg68_bus.v): the caches have an even and an odd bank of 16-bit
  words; an aligned pair is row r of both. A word-aligned pair is the
  odd bank's row r and the even bank's row r+1. Both banks read the same
  row today (`ic_ra`, the data cache at `ic_ra` too). Hit test
  `cc_long = k_long_ack && cc_on && cc_hit_e && cc_hit_o` with one wanted
  tag. Data: `k_din_hmux` (data_in_hi) and `k_dat` pick `k_din_ce` /
  `k_din_co`.
- SDRAM (sdram_ctrl.v, TG68: pair read / write): the second READ /
  WRITE goes to `{cur_col[8:1], 1'b1}`, the odd column of an aligned
  pair. `rp_al` / `dp_pair` / `k_rpair` / `k_wpair` say "aligned pair".
- Chip RAM and the old route: 16-bit bus, never paired (no change).

## The change, in order

1. Kernel (change 7, `-- Base64 change 7`): `cand` with `addr(0)='0'`
   (word-aligned) instead of `addr(1 downto 0)="00"`; behind a generic
   so the old rule can be built (`DP32` bit 3, say).
2. Adapter, caches: the even bank's read row = `ic_ra + k_addr[1]` for a
   data access (a second read address for the even bank; the fetch path
   unchanged). No pair when the row wraps (r = all ones): `k_long_ack`
   stays 0 then. The wanted tag for the even word is the same except at
   that wrap, which is excluded. `k_din_hmux` / `k_dat`: for a pair at
   k_addr[1]=1, data_in_hi = the odd bank, data_in = the even bank.
3. Adapter, writes: a posted pair write to fast RAM updates both cache
   words (already two single-word updates, `pw_upd` / `pw_upd2`: check
   they use a and a+1, not the aligned pair's rows).
4. SDRAM: the pair's second column = `cur_col + 1` (the same for aligned
   pairs); no pair when `cur_col` = 511 (the row's last column: the next
   word is in another row): `rp_al` and the write's pair flag become
   "word-aligned and not the row's last column".
5. Prefetch buffer and the speculative read beside a data-cache lookup:
   check every place that assumes a pair starts at an even word.

## Tests

- `sh sim/run.sh isa` (0 differ from v2.1; gen_isa: long accesses at 2
  mod 4 in every addressing mode, at a cache row's last word, at an
  SDRAM row's last column, read-modify-write .l, movem.l at 2 mod 4).
- The three regression sims, the benches; bench c must fall by about 5%.
  tb: every pair hit's two words against the shadow (`chk_word` on both,
  as today, at the right addresses).
- Mutants: the even bank's row without the +1 (stale word: isa and the
  shadow check fail); the data halves not swapped; the SDRAM second
  column the old odd one.

## Numbers

bench c ~-5%; copy / read (aligned, so unchanged), wrfast, etc.
unchanged or better.

## Timing (the risk)

The +1 on the even bank's read row is in the kernel -> cache RAM path
(2T; 1.15x at 22x in step 26b, against the design's worst 1.56x). The
data-half swap is in the adapter -> kernel path (2T). 32 seeds; stop and
report if the 22x ratio rises more than ~0.03x or the pass rate falls
below a few seeds in 32.

## Log

(the builder writes here)
- Measured first: of bench c's 663 long accesses at 2 mod 4, 327 are
  reads (315 hit the data cache on their first word) and 336 writes.
- **Phase 1, writes** (kernel change 7 + adapter + SDRAM controller):
  `cand` at any even address; `k_wpair` also at 2 mod 4 except a 1 KB
  block's last longword (`k_addr[9:2]` all ones: the next word is in
  another SDRAM row, and every 8 KB another cache tag); `pw_upd2`
  updates `pw2_a` = a_r + 1 (the next row's even word; its instruction-
  cache entry always dropped, DECIDE did not look it up); the prefetch
  word is dropped on any 2 mod 4 pair write; sdram_ctrl's second column
  `cur_col + 1` (the same for aligned pairs). `WPAIR2_DEFAULT` (1).
- First try failed everything (isa, bus bench exception frames): the
  kernel's `addr_p2` was `addr(31 downto 2) & "10"`, the second word only
  at 0 mod 4, and every cand path uses it even when long_ack is low.
  Now `addr + 2`. Then: isa 0 of 1,830 differ; bus, fastmem PASS.
- bench c 60,792 -> **59,376 (-2.3%)**, write pairs 420 -> 755; coff
  117,048 -> 115,884 (-1.0%); copy, read, wrfast, wrmix unchanged.
- test_top.s: a pair at 2 mod 4 read back (cache and, after evicting by
  the 8 KB alias, SDRAM; both words), a 1 KB block's last longword (no
  pair), code under a pair's second word dropped. Mutants: the SDRAM
  second column the old odd one (fails), `pw2_a` the old index (stale
  data, fails).
- **Phase 2, reads** (data-cache pair hits at 2 mod 4): the data cache's
  even bank reads row + 1 for an address at 2 mod 4 (`dc_ra_e`, from the
  kernel's address only; the predictor's step-clock read unchanged);
  the pair accept in DECIDE's lookup at 2 mod 4 by the same 1 KB rule;
  data_in_hi takes the odd bank at 2 mod 4, data_in `a_r[1] ^ long_ack`
  (was OR). A miss at 2 mod 4 goes on narrow (no SDRAM pair read: 315 of
  327 such reads hit the cache). `RPAIR2_DEFAULT` (1).
- isa 0 of 1,830 differ; bus, top, fastmem PASS. **bench c 59,376 ->
  57,972** (read pairs 411 -> 725): **60,792 -> 57,972 for the step
  (-4.6%), 63,900 -> 57,972 from v2.1 (-9.3%)**. coff, copy, read,
  wrfast unchanged.
- Mutants: the even bank without the +1 (bench c and, with $6200 cached
  first, fastmem: stale data); the halves not swapped (bench c).
- Full regression PASS (bus, top, fastmem, PERF=0, CAL_TEST, isa 0
  differ, every bench, bench sd); bench c at 20x 36,816 -> 35,184, at 22x
  33,564 -> 32,028; bench op 18,480. Build: `build.py full --kopt-on`
  (fast branches on from power-on, as 26b), 32 seeds.
- **Build: 0 of 32 seeds pass, all on the SDRAM pins** (setup: high byte,
  pins 8-15 at rows Y26-Y35, 4.0-6.1 ns; seed 28 also hold 1.50 on pin 6).
  The low byte lands at 2.0-3.7 ns; the placer put the high byte's
  registers far from their pins. Glen chose option 2: place the capture.

### Step 26d: the SDRAM read capture placed (part of 26c)

- yosys drops a `BEL` attribute on an inferred register and keeps it on
  a `TRELLIS_FF` instance; nextpnr 0.11 honours it. Column X71 has no
  slices (the pins are at X72); X70 is the last logic column.
- Test designs on the real pins (pad -> register D, with setup): FFs at
  X70 without a LUT 0.5-1.0 ns, X62 0.8-1.3; with the dp_rdata mux LUT
  (free) and three FFs per bit in one tile: X70 1.00-2.23, X60
  1.69-3.23, **X50 2.02-3.36** (the middle of the 1.55-4.50 window).
- `scripts/gen_dq_cap.py` writes 64 instances: per bit one tile in its
  pin's row, slice A k_din_dw, B dp_q, C pf_d, D sdram_ctrl rdata (FF0;
  each register its own enable, so its own slice), bits sharing a row at
  X50, X49, X48. The enables are the loads the sequencer had: `kdw_ce`
  (DWAIT on dp_ack), `dpq_ce` (that, every DDATA, a prefetch's ack),
  `pfd_ce` (every DDATA, every prefetch clock), all `!extReset`;
  `rdata_ce` (S_RD_DONE, LSR = reset). `sim/trellis_ff.v` models the
  primitive, so the sims run the same instances.
- bus, top, fastmem, isa (0 differ), bench sd PASS; bench c 57,972
  (unchanged). Mutants: dp_q without the DDATA load (fastmem: stale
  cache data), pf_d without the prefetch load (fastmem: chip code
  tests fail).
- **Build trial (seeds 1-4, static placer): nextpnr crashes on every
  seed** in the simulated-annealing refinement after the static placer
  ("thrown Wasm exception", no message, iteration 1, temperature 0).
  Reproduced on test designs: one pinned FF, or one LUT feeding one or
  two pinned FFs, places; one LUT feeding three pinned FFs (one tile or
  three), or eight bits of one-LUT-per-FF, crashes, and which bit sets
  crash is not monotonic (bits 0-3 + 5 crash, + 5 and 6 do not). A dummy
  FF1 beside each pinned FF0 (same CE) does not help. The heap placer
  places and routes the same designs. yowasp-nextpnr-ecp5 0.11.1 is the
  latest. Next: the full design with `PLACER=heap`.
- **Heap placer, seeds 1-4 (rdata without reset):** pins PASS on all four
  (setup 3.47-4.44, hold 1.76-2.14), but logic -> logic 1T fails by
  0.29-1.73 ns (old-route bus: ASn -> autoconfig dtack -> tmr), 22x ratio
  1.86-2.09x (static builds ~1.66x). Static placer on the same netlist:
  still crashes. nextpnr 0.10 (venv): places the test designs, but the
  full design's static placer did not converge in 3 hours (62,000
  iterations, MUL overlap stuck at 15%); stopped. **Stopped and reported
  to Glen** with options: 32 heap seeds; nextpnr from source (crash fix
  and/or Python placement); rdata_live straight into the registers (no
  placement, shorter paths, a 12x hold test); one clock on SDRAM reads.
- **Glen: option 2, nextpnr from source.** prjtrellis master (2d12005)
  and nextpnr master (87109b99, 0.11.1 + 133) built natively under
  /home/user (ECP5 only, private prefix; the yowasp tools untouched).
  Master crashes the same way, now with a message: `slot == nullptr`
  (ecp5/arch.h:586) from placer1's chain swap in the refinement.
  CHAIN_DEBUG showed the cause: the static placer binds a `BEL`
  attribute on the one cell only; for a FF that is the child of its
  LUT's cluster, the legaliser then places the cluster from the free
  root and moves the "fixed" FF with it, and the refinement later swaps
  it onto a really fixed FF's slot.
- Patch (`scripts/nextpnr-fixed-cluster.patch`, 2 files): placer_static
  `prepare_cells` binds the rest of a cluster around a BEL-fixed child
  (STRENGTH_USER, the root's z found by trying the tile's slots); placer1
  refinement skips clusters with a fixed member. Test designs c2 (one
  LUT -> 3 FFs, as the real design), c6, c7, v4: place and route, all 48
  / 64 pinned FFs at their BELs; c2 pin paths 1.76-2.83 ns.
- **Full build, patched native nextpnr, static placer, router1, seeds
  1-4: 4 of 4 PASS** (before: 0 of 32). Worst 1T +0.76 / +1.27 / +1.17 /
  +1.31; 22x 1.696x / 1.617x / 1.632x / **1.610x** (seed 4; v2.1 1.662x);
  pins setup 3.00-3.26, hold 1.97-2.19. Test bitstream: seed 4,
  `bitstreams/step26c_pairs/`. `scripts/build_nextpnr.sh` rebuilds the
  tool (prjtrellis 2d12005, nextpnr 87109b99 + the patch).
- **Glen, hardware (seed 4, step26c_pairs):** boots; Frontier CPU timedemo
  10 runs in a row at 22x, all completed. Caches on, against v2.1:
  Frontier CPU 36.0 / 47.6 / 59.6 / 65.3 fps (12/16/20/22x; +6.3 to
  +6.5%; +4% on 26b's 34.5 / 62.7), Frontier timedemo 29.0 / 33.1 /
  35.9 / 36.9 (+2.2 to +4.3%), xSysInfo 20072 / 26543 / 33386 / 36500
  (+5.7 to +6.5%), fast RAM 23.80 / 29.55 / 36.76 / 40.44 MB/s;
  SysInfo 11536 / 15394 / 19247 / 21179 and AIBB MemTest 16.69 / 21.13 /
  26.32 / 28.90 unchanged; SD 2.0 / 2.2 / 2.7 / 3.0 MB/s. Caches off:
  SysInfo 4514 / 5948 / 7471 / 7501, MemTest 8.29 / 10.39 / 13.20 / 13.86,
  xSysInfo 9867 / 12636 / 14074 / 16635. Glen saw a caches-off drop; no
  v2.1 caches-off numbers are recorded, so he is rerunning v2.1 (sim
  coff: -1.0% clocks, i.e. faster).
- **Glen, caches off, both builds at every speed:** the same within noise
  (AIBB identical; xSysInfo +3.0 / -1.7 / +0.8 / +0.6%), except SysInfo
  at 22x: 7494 and 7501 (two runs) against v2.1's 8106 (one run). SysInfo
  at 20x on the test build gave 7471 and 6974 in two runs, so it swings
  ~7% on one bitstream. Sim, bench coff, v2.1 -> 26c: 12x 120,024 ->
  115,884 (-3.4%), 20x 78,516 -> 75,996 (-3.2%), 22x 71,664 -> 69,300
  (-3.3%): the design is faster with the caches off at every speed.
- bench coff at 20x / 22x failed tb_top's WR4 check (0 single writes in
  4 clocks): the sk_ counters time steps on clk12 and only the FPAIR
  check next to it was limited to 12x; v2.1 passed there by chance. The
  WR4 check is now 12x only too (bench-only change); coff 12x / 20x /
  22x and c PASS, clocks unchanged.
