# Plans: what is in progress, what is next

Start every session here. One model plans a step, another builds it (see
`CLAUDE.md`, "How we work"). A plan file gives the change, the tests, the
numbers that must not move, the acceptance criteria, the fallbacks and
when to stop and report. Results go in the plan's own log section.

## State (updated 27 November 2026, v2.1)

- `main` = **v2.1**: steps 17 to 21, exp-router1, exp-22x and step 24
  (run-time 12x / 16x / 20x / 22x, pin-fed PLLs). Runs on Glen's A500+ at
  all four speeds, the Frontier CPU timedemo ten times in a row at 22x.
  Released bitstream = step 24's seed 26.
- Next: item 3 of the long plan below (step 24, its first item, is done;
  24b, the SDRAM outputs, waits for a reason: nothing has failed there).
- **9 December 2026: v2.2 released as step 38** (`release-v2.2b`,
  squash-merged to `main`; the first candidate, merged as 7544aec, was
  never published). Step 38 (`step38-core.md`): the CPU core push, kernel
  changes 9-17. On Glen's A500+ at all four speeds, no slips: against
  v2.1 SysInfo +9.4%, AIBB +13%, xSysInfo +18%, Frontier CPU +16.5%.
  Glen considers the project essentially complete. What is left in the
  core is under 1% (step 38's item 10); the one larger idea is fetching a
  branch target in the branch's decode step (an adapter predecode,
  estimated 3-6%, several days, a timing risk at 22x), not planned.
  Step 36b (timing only) is not in v2.2; its branch was removed with the
  others after the release (the plan file describes the change).
- **9 December 2026:** Glen removed all the old step branches and their
  test bitstreams; branch names below are history.
- **8 December 2026: v2.2's first candidate merged** (`release-v2.2`, squash-merged to
  `main`): step 37 with the 7 MHz diagnostics off, `speed` 2.1. Runs at
  all four speeds, no slips; against v2.1 SysInfo +3.7%, AIBB +13%,
  xSysInfo +12%, Frontier CPU +10%. Next: step 36 stage 2 (the
  early-fetch compare's late select, `step36-late-select.md`), then the
  long plan's kernel-step items.
- **7 December 2026:** steps 35a-37 run on Glen's board
  (`step37-slip-tol`, on 36 on 34): the 7 MHz capture measured (four
  samples, move counters: noise with a long tail at 22x, no drift) and
  settled (the aligner re-locks after 16 disagreeing edges, the swap
  needs 4 moves in 0.6 ms); step 36 made the build robust to small
  additions. 22x Frontier CPU 5 runs: no slip, no swap, the sample in
  use never moved; seed 9, 1.616x. 35b (choosing among four) dropped:
  the noise reaches every point. Next: back to the long plan.
- **6 December 2026 (later):** step 34 (shorter step-decision heads,
  `step34-decide`, on 32) runs on Glen's board at 22x: the same CPU as
  step 32, more margin (8 of 8 seeds, 1.638x). Step 33 (a DELAYF input
  delay swept on the 7M pin, `step33-7m-delay`, rebuilt on 34 as
  `step33b-7m-delay`) **failed**: the delay never moved on hardware
  (Trellis has no bit for DELAYF's MOVE / DIRECTION) and the build with
  it crashed at 22x; the same build without it (D2) runs. Next: a 7 MHz
  capture without DELAYF (`step33-7m-delay.md`, conclusion).
- **6 December 2026:** step 32 (SDRAM requests a clock sooner,
  `step32-sdram-req`, on 31) runs on Glen's board: caches off SysInfo
  +8-9%, AIBB +4-12%, fast RAM +7.5%; seed 21, 1.623x at 22x. The 7 MHz
  capture slipped at 22x again (as step 27's build; 30 and 31 clean):
  `later-7m-capture.md` proposed next. Since v2.1: SysInfo +3.6%,
  Frontier CPU +10%, AIBB +14%; caches-off SysInfo +17.7% / +8.1%
  (12x / 22x, against Glen's v2.1 caches-off rerun, 4512 / 8106).
- **4 December 2026:** step 31 (early fetch, `step31-early-fetch`, on
  30) runs on Glen's board: SysInfo +2.4%, xSysInfo +2.6%, Frontier CPU
  +1.6%; stable at 22x at 1.674x. Since v2.1 (steps 26b-31): SysInfo
  +3.7%, Frontier CPU timedemo +8.7%, xSysInfo +12%, AIBB +8%.
- **3 December 2026:** step 30 (pair writes in 4 clocks,
  `step30-wpair4`, stacked on 27 with the step 28 / 29 measurements) runs
  on Glen's board: AIBB +4%, xSysInfo +1%, stable at 22x; seed 1 needs
  1.57x at 22x. Next: step 31, jump-target fetches in 4 clocks
  (`step31-early-fetch.md`, planned and measured: up to -1.7% bench c).
  Measured and dropped: untaken Bcc.s in 1 step (step 28, 0.6%).
- **3 December 2026:** step 27 (data-read predictor, `step27-dpred`,
  on top of 26c) runs on Glen's board: SysInfo +1.2%, AIBB +4%,
  xSysInfo +2-3%. At 22x the 7 MHz capture slipped once in a long run:
  planned for later, `later-7m-capture.md` (Glen: the planned
  optimisations first).
- **29 November 2026:** steps 26b and 26c (+ 26d) run on Glen's A500+
  at all four speeds (`step26c-calls`, seed 4, `step26c_pairs`):
  Frontier CPU timedemo +6.4% on v2.1, ten runs in a row at 22x. Not on
  `main` yet; builds from 26d need the patched nextpnr
  (`scripts/build_nextpnr.sh`).
- The old step and experiment branches are still on GitHub, with their
  test bitstreams (archiving them as tags is Glen's to do: this
  session's git access cannot push tags or delete branches).
- New work branches from `main`. The numbered entries further down are
  the history of how v2.0 and v2.1 were reached.

## The long plan (agreed with Glen, 27 November 2026)

1. ~~**Step 24**~~ (`step24-sdram-io.md`): done, the SDRAM data pins in
   the timing check (Glen chose that over I/O-cell capture, which cost a
   clock on every read). **24b**, the SDRAM outputs, only if something
   points there.
2. ~~**A v2.1 release**~~: done (27 November 2026).
3. **Smaller measured items**, each 1-5%: one clock off every SDRAM
   request (buys back step 24's read clock; caches-off code like EON);
   a second posted fast RAM write (1.7% of Frontier). (**Not the Chip
   RAM write buffer**: step 18 judged a deeper one not worth it, and
   Glen confirmed, 4 December 2026: the 5.5% of the Frontier CPU
   timedemo spent with it full is a bound, not a gain; Chip RAM itself
   drains at ~78 fast clocks a write, so sustained CPU drawing waits
   for the bus whatever the depth. It was listed here again by
   mistake.)
4. **Fewer kernel steps per instruction** (step 26: 26a, the instruction
   test suite, done; 26b, taken short branches in 2 steps, done and run
   on Glen's board, +2.1% Frontier CPU timedemo; 26c, 32-bit pairs at
   4n+2 with the SDRAM capture placed (26d, patched nextpnr), done and
   run on Glen's board, +6.4% Frontier CPU timedemo on v2.1, branch
   `step26c-calls`; next: another change from the list below) (the 68030-style gain: the
   core's own steps are 79% of Frontier's time): an instruction-level
   test suite in the sim first, then one change at a time (taken
   branches, the memory-destination fourth step, `clr`, `lea`, `movem`,
   a 2-bit divider).
5. Not speed, noted only: an MMU or an FPU (very large; probably does not
   fit beside the rest).

Measured and not worth building (do not redo): burst cache fills
(step 23, 0.8-1.3% Frontier), a branch-target table (step 22's
measurement, net 0.8%), the data-read predictor (step 22, ~1%, parked),
16 KB caches (1-2.5%), STEP = 3, 24x.

## Next, in order (details: `strategy-after-v2.md`)

1. ~~Step 17~~, `step17-icache-tag-drop`: **runs on Glen's A500+ at
   12x, 16x and 20x** (seed 10, `tg68/bitstreams/step17_ickeep/` on that
   branch). Benchmarks as v2.0, as the sim predicted. One addition to
   the plan (Chip RAM mirrors), see its log. Eon (trackloaded demo)
   runs; Hardwired refuses accelerators on v2.0 too. New baseline: Glen's Frontier
   "CPU" timedemo (31.1 / 41.2 / 57.1 fps).
2. **Step 18**, `step18-perf` (counters in a test build and the `perf`
   command): **built and run** (per-workload numbers in its log: Frontier
   CPU timedemo bound by the Chip write buffer 5.5%, cache misses 4.9%,
   internal steps 21.7%; step 20 not worth it now) (`tg68/bitstreams/
   step18_perf/` on that branch, seed 2, routed with router1). Its log
   has a finding for the planner: router1 passed 14 of 16 seeds where
   router2 could not route this build at all.
3. **`exp-router1`**: step 17's design routed with router1: 16 of 16
   seeds pass, seed 7 1.433x at 20x (best yet). **Runs on Glen's board at
   all speeds, hours at 20x; router1 is now the default flow.**
4. **Step 19**, `step19-barrel` (the barrel shifter; built by a second
   collaborator, 0 of 48 seeds with router2, fallback taken; then
   `exp-router1` merged in and rebuilt with router1): **14 of 16 seeds
   pass**, seed 2 1.459x at 20x. **Runs on Glen's board at all speeds**:
   SysInfo +3%, Frontier CPU timedemo +7% at every speed; long run to come
   (`tg68/bitstreams/step19_barrel/`). Step 20 and a deeper write buffer:
   not worth it (step 18's log).
5. **Step 20**, `step20-wr4` (`step20-wr4.md`): word and byte writes to
   fast RAM in 4 clocks. Built, 16 of 16 seeds pass, seed 11 1.491x at
   20x; **runs on Glen's board at all speeds** (Frontier CPU timedemo
   +1.2 to +1.6%). (The 16 KB caches that the strategy
   called step 20 are shelved: step 18's numbers.) Next of the small
   CPU-side items: 32-bit operands as one pair again (backlog speed 5 /
   strategy 4.1), then data-cache hits in 4 clocks.
6. **Step 21**, `step21-fpair` (`step21-fpair.md`): 32-bit operands as
   one pair again (step 15's predictor behaviour, which 15b removed for
   timing). bench c -0.45%; SysInfo is the number it is for. 15 of 16
   seeds pass, seed 14 1.470x at 20x; **runs on Glen's board at all
   speeds: SysInfo +3.6%** (15b's loss was real).
7. **Step 22** (`step22-dpred.md`): data-cache hits in 4 clocks by
   predicting the next data address (the word after the last read).
   Measured: about 1% (bench c 1.2%). A branch-target table for jumps
   nets only 0.8% (it costs the sequential prediction) and is not
   planned. **Parked** (Glen: about 1% is not worth the timing risk).
8. **`exp-22x`** (`exp22x.md`): 22x (156 MHz), and four speeds in one
   build (12x pin; 16x and 20x sharing one PLL; 22x on the other).
   Built: 16 of 16 seeds pass, seed 15 1.646x at 22x; the 7 MHz-fed build
   (`--pll7m`, seed 12, 1.596x at 22x) **runs at 22x on Glen's board,
   for some time: SysInfo 21165 (+10% on 20x), Frontier CPU timedemo
   +9.6%**; 12x-20x as step 21. The pin-fed build (seed 15) runs at 22x
   too, the same (SysInfo 21163); in both the 7M sample in use moved now
   and then at 22x (no slip): 22x's own. Over a longer session the
   7 MHz-fed build swapped streams once by itself (step 14's automatic
   swap, as designed); no difference shown between the clock sources.
9. **Step 23**, `step23-burst` (`step23-burst.md`): burst cache fills
   (Glen's choice). **Parked after measuring**: Glen's counter runs at
   20x give 0.8-1.3% on Frontier, under 0.7% elsewhere, 0 for EON (caches
   off). Found on the way: **the SDRAM data pin -> register paths are not
   timed** and decide 22x (seed 7 froze on the switch, seed 4 halfway
   through Frontier; the exp_22x builds, with faster pins, ran;
   `scripts/sdram_pins.py`). Next: step 24.
   Original note:
   A miss fills a line of 4 or 8 words (SDRAM burst, both cache banks a
   clock) while the CPU carries on with the first word; today a miss
   brings one pair (32 bits) and a one-word prefetch. Expected: sequential
   fast RAM reads (AIBB MemTest, xSysInfo fast RAM, new code) perhaps
   +20-40%; Frontier perhaps 2-3% (its misses cost ~5%, step 18). Nothing
   with the caches off or for Chip RAM. **Measure first** (how many misses
   a 4- or 8-word line would turn into hits, bench c and the memory
   benches), then plan: SDRAM controller bursts, writes during a fill, an
   access to the line while it fills. The fast RAM path is already
   synchronous (the direct port, step 3); the Amiga's bus cannot be. Then the same from the Amiga's 7 MHz clock (`exp-7m-pll`
   stage 1 was built from v2.0 and never tested).
10. ~~**Step 24**~~, `step24-sdram-io` (`step24-sdram-io.md`): **released
    as v2.1.** The SDRAM data pin paths in `check_timing.py` (longest
    <= 4.50 ns, shortest >= 1.55 ns, from step 23's builds on hardware);
    `build.py` picks the lowest 22x ratio. 3 of 32 seeds pass; seed 26
    runs at all four speeds. (The I/O-cell capture of the first plan cost
    one clock on every read at every speed: dropped.)
11. The smaller items (section 4 there, and `backlog.md`): each needs a
   plan from the planner first.

## How v2.0 was reached (history)

1. ~~`tooling-build-seeds.md`~~ **done** on branch `tooling-build-seeds`
   (from `step15-fetch-predictor`): `build.py full --seed 1 --seeds 9`
   now runs 4 seeds at a time and prints a table. Build step 15b from
   this branch.
2. ~~`step15b-predictor-timing.md`~~ **built** (A and B kept, C reverted;
   see its log). Waiting for Glen's test. Get step 15's
   kernel -> logic margin back and more seeds passing, with no change in
   behaviour. Three small changes, measured one at a time.
3. ~~`step16-clkena-copies.md`~~ **built, not shipped**: no seed passes
   (15b: 5 of 18). Findings in its log, for the planner. Step 15b stays
   current. Was: Timing margin only, no
   change in behaviour: the kernel's clock-enable copies become active
   high (no inverter in front of the ALU), a fourth copy takes half of
   the busiest one's loads, and the data cache stops sharing the
   predictor's read address. Needs GHDL (`setup_cloud.sh` installs it):
   the kernel netlist is regenerated.
4. **`exp18x.md`** **18x works on Glen's A500+** (seed 3, 1.42x the
   worst-case model): SysInfo +12.9%, AIBB +12.2%, xSysInfo +10.8% over
   16x, Frontier timedemo +5.9%. Results in its log. Next, for the
   planner: the real four-speed step (12x/14x/16x/18x, 14x+16x on one
   PLL). Was: an experimental bitstream with 18x
   in place of 14x, to find out on Glen's board how much real margin
   there is. The planner's view after step 16: margin restructuring has
   stopped paying (placement noise is larger than the gains); 5 of 18
   seeds passing is enough to keep building; a faster clock is the
   biggest speed-up left.
5. **`exp20x.md`** **20x works on Glen's A500+** (branch `exp-20x`, seed
   10, 1.54x the worst-case model): SysInfo 18024 (+25% over 16x, +67%
   over 12x), xSysInfo fast RAM 36.85 MB/s, Frontier +8.7% over 16x.
   **Glen's decision: release with 12x, 16x and 20x only** (14x and 18x
   are not a big enough step). `exp-20x` already is that design (16x on
   its own PLL as since step 13, 20x on the other), so the release step
   is a clean-up and rename of this branch; see the end of its log.
6. Anything in **`backlog.md`** needs a plan written first (by the
   planning model, with Glen choosing the order).
