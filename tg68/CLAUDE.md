# CLAUDE.md: TG68 (68020) build for the Base64 accelerator

Briefing for Claude Code, loaded in full at the start of every session and
again each time it is edited. **Keep it short.** Step history lives in
`docs/HISTORY.md`, work in progress in `plans/`, user documentation in
`README.md`. Read those in parts (grep for the step or the signal), never
whole, and do not copy results into this file.

This folder (`tg68/`) is a self-contained alternative gateware for
jbilander's Base64 Amiga 500 accelerator. It replaces the fx68k 68000 with
TobiFlex's TG68K.C in 68020 mode and keeps the fx68k build's fast RAM, SD
card, autoconfig and MapROM. Outside `tg68/` there is only the front-page
README.md and a short CLAUDE.md (the upstream files were removed at v2.0).

## Owner and hardware

- Glen: electrical engineer, Amiga hobbyist, works on **Windows**. He tests
  everything on real hardware and reports SysInfo / AIBB / xSysInfo
  numbers. Nothing counts as done until he has run it.
- Target: Base64 Rev C carrier, iCESugar-Pro (Lattice
  **LFE5U-25F-6BG256C**), in an **A500+** (Kickstart 1.3, 2.04, 3.1, 3.2,
  DiagROM). SDRAM: IS42S16160J-6.
- Bitstreams load by copying the `.bit` file onto the iCELink USB drive. An
  incomplete copy can boot to lit LEDs but not run: if a build that should
  work does nothing, flash it again first.

## How we work: one model plans, another builds

Glen uses a larger model to **plan** each step and a smaller one to
**build** it.

- **`plans/README.md` is the index**: what is in progress, what is next,
  what is waiting for Glen. Start every session there.
- **Building (the usual session).** Follow the step's plan file. It gives
  the change, the files, the tests to add, the numbers that must not move
  and the acceptance criteria. Do what it says, in its order. Record
  results in the plan file's log section as you go (seed tables, bench
  numbers, what was tried), not in this file.
- **Stop and report to Glen, do not improvise, when:** an acceptance
  criterion cannot be met after the fallbacks the plan lists; a test fails
  in a way the plan does not explain; the fix would change behaviour the
  plan did not mention (bus timing, cache coherency, anything on the
  Amiga's pins); or the plan is wrong. Say what you found and what the
  options are. A redesign is the planner's job.
- **Planning.** Write `plans/<step>.md` in the same form as the existing
  ones: goal, background (with file and signal names), the change in
  order, tests and mutants, numbers that must not move, acceptance
  criteria, fallbacks, stop conditions. Measure before designing: the sim
  has counters for most questions (`sh sim/run.sh bench c`).
- When a step is finished and Glen has run it: add its bullet to
  `docs/HISTORY.md`, its row to the results table there and in
  `README.md`, and update `plans/README.md`. Only then change the short
  "Current state" list below.

## Layout

```
rtl/base64_tg68/   top level (base64_tg68_top.sv), bus adapter (tg68_bus.v),
                   clock generator (clkgen.v)
rtl/tg68/          TG68K.C VHDL (m1nl's fork, a8e6f38) with FIVE marked
                   changes, the tg68_020.vhd wrapper, and tg68_020_b0.v, the
                   GHDL-converted netlist that is actually built (regenerate:
                   YOSYS=yowasp-yosys sh scripts/gen_tg68.sh, ghdl 4.1.0)
rtl/base64_fx68k/  copies of the fx68k build's slaves; every change is
                   marked "TG68:" with the reason
scripts/           build.py (yosys -> nextpnr -> ecppack), check_timing.py
                   (the real timing sign-off), setup_cloud.sh
constraints/       pin constraints (nextpnr .lpf)
sim/               Verilator benches and test programs; sim/README.md
sw/                maprom and speed commands (68000 asm)
docs/HISTORY.md    how every step works, results, ideas (read on demand)
plans/             the current plan, the queue, the backlog
bitstreams/        test and release outputs, NOT in git (see below)
```

## Commands

```
sudo bash tg68/scripts/setup_cloud.sh          # if verilator / yowasp-yosys / m68k gcc are missing
sh sim/run.sh bus | top | fastmem              # the three regression benches
sh sim/run.sh bench c|copy|read|scatter|readoff|chip|wrfast|wrmix|sd
sh sim/run.sh bench op                         # clocks and kernel steps per instruction
sh sim/run.sh isa                              # step 26a: 1,800 instruction cases against the v2.1 core's results (isa_ref.hex)
VLFLAGS=-DS15_DEFAULT=0 sh sim/run.sh ...      # the same with step 15 switched off
python3 scripts/build.py full --seed 1 --seeds 8   # 4 seeds at a time, build/full/seed<N>/, table in seeds.txt
python3 scripts/build.py full --skip-synth --seed 9 --seeds 8   # more seeds, same netlist
python3 scripts/check_timing.py build/full/base64_tg68.sdf --paths 4 [--freq 113.51|141.88]
python3 scripts/build.py full --perf ...       # step 18 counter test build, build/full_perf/ (sims: PERF=0 for without)
```

Toolchain: yowasp-yosys 0.70, yowasp-nextpnr-ecp5 0.11 (v2.1 and earlier;
from step 26d: nextpnr master + `scripts/nextpnr-fixed-cluster.patch`,
built by `scripts/build_nextpnr.sh`, passed as `NEXTPNR=`), ecppack
(fpga-trellis), Verilator 5.020, binutils and gcc for m68k-linux-gnu.
Synthesis: `synth_ecp5 -abc9`, keep_hierarchy on the TG68 modules, then
flatten. nextpnr: `--placer static --router router1` (from exp-router1:
16 of 16 seeds pass against router2's 2 of 16, more 20x margin; v2.0 and
steps up to 18 were router2: `ROUTER=router2` rebuilds them byte for byte).
**ecppack stays plain by default**; `--compress --freq 38.8` gives the
`_fast` files. `--spimode dual-spi --freq 62` never loaded on this module.

## Rules for every change

1. **All three sims pass** (`bus`, `top`, `fastmem`), plus `bench sd` if
   the bus or the slaves were touched. Add a test for new behaviour, and
   break the new logic on purpose to see the test catch it.
2. **`check_timing.py` says PASS at 12x.** nextpnr's own FAIL is expected:
   it times every path as one clock, and the kernel is multicycle. The
   checker gives each start/end register class its real budget (table in
   README "Timing"). **When you add a register, decide its class**; fix
   the classifier with a reason in a comment and a test bench assertion
   that proves the budget, never accept a fake pass.
3. **Fix structure, don't seed-hunt.** A path that misses by more than
   about 0.5 ns on several seeds gets restructured. What has worked:
   register a decode a clock early when its inputs are stable; load data
   registers unconditionally and put conditions only on enables or valid
   bits; keep new registers out of the kernel-step decision (`step()` in
   tg68_bus.v), which is the tightest 1T path in the design.
4. **Ship only 12x builds that pass timing, SDRAM pins included.** A
   0.5 ns miss failed on hardware once (step 11). Score the same build at
   16x (113.51 MHz), 20x (141.88 MHz) and 22x (156.07 MHz) by the worst
   delay/budget ratio; it cannot pass there. Builds at up to 1.31x (16x),
   1.58x (20x) and 1.674x (22x, step 31) have run on Glen's board. `build.py` picks
   the passing seed with the lowest 22x ratio.
5. **Keep the previous known-good step.** Each step's bitstreams go in
   their own `bitstreams/stepN_name/` folder with timing reports.
6. Changes to `rtl/base64_fx68k/` files are marked `TG68:` with the reason.
7. **One build, every speed: 12x, 16x, 20x and 22x** (v2.1; Glen's
   decision: no 14x or 18x). The build switches at run time (`speed`). In the RTL the
   20x clock still carries the old 14x names (`c14`, `lock14`, `u_pll14`,
   speed code 1): those are the names of the tested build. The `--x16` board-mod build is no longer built,
   simulated or shipped; its `ifdef TG68_X16` code stays, frozen at step
   14b. Clock-dependent logic goes into the run-time speed settings (`spd`
   and the registers loaded from it), not an ifdef.
8. Update `README.md` (status, bitstream table, feature text, timing
   table) with the code.

## Git and GitHub

- **One change per branch**, named after it (`step17-...`), from `main`.
  Branches stack while earlier steps wait for a hardware test. The old
  step branches (with their test bitstreams) are still on GitHub: this
  session's git access cannot push tags or delete branches, so archiving
  them (tag, then delete) is Glen's to do on GitHub.
- **Commit author:** Glen Milford <casualretrogamer@outlook.com>. **No
  Co-Authored-By or other attribution lines** (Glen's instruction).
- **No pull request, merge or release unless Glen asks.** A release: a
  PR to `main` without binaries, squash-merged; the zip and the notes go
  to Glen, who publishes the GitHub release. Release credits name Glen
  and Claude (his request for v2.0). No force-push
  to `main`, no rewriting history that is on GitHub.
- **Test bitstreams:** commit them to the step's branch under
  `tg68/bitstreams/stepN_name/` with `git add -f` (the folder is
  gitignored), as their own commit whose message says "Drop this commit
  before merging". `_plain` and `_fast`, `timing_full.txt`,
  `timing_full_at16x.txt`, `timing_full_at20x.txt`, and the `speed`
  command. Give Glen the direct links
  (`https://github.com/CRG-Glen/base64_gateware020/raw/<branch>/tg68/bitstreams/...`).
- Commit and push finished work before ending a turn; the session's
  container is temporary.

## The design in one page (details: docs/HISTORY.md, README.md)

- **One clock** (85.13 MHz at 12x; 16x and 20x from two PLLs through a
  glitch-free fabric mux in `clkgen.v`, switched at run time by the
  sequencer in the top level). The TG68 kernel is clock-enabled and
  **multicycle**: `tg68_bus.v` steps it at most every STEP = 4 clocks and
  reads its outputs SETTLE = 3 clocks after a step.
- **Adapter sequencer (tg68_bus.v):** SETTLE -> DECIDE, then one of: an
  internal step (4 clocks); a predicted fetch (step 15, 4 clocks); a
  prefetch-buffer hit (FINISH, 5); a cache lookup (CCMP: a hit steps
  there, 5; a miss goes on to the SDRAM or the bus); a posted fast RAM
  write (FINISH, 5); a direct SDRAM read (DWAIT, DDATA); an old-route
  68000-style bus cycle (SETUP, WAIT, LATCH, FINISH).
- **Caches:** two 8 KB direct-mapped caches (instruction, data), one
  16-bit word per entry, two banks each (even and odd words) so an aligned
  longword is one read. Fast RAM and Kickstart are cacheable; the
  instruction cache also holds Chip RAM code. Write-through; both follow
  CACR EI; CACR CI/CEI, reset and a MapROM change flush both. The cache
  RAMs are read from the kernel's address on the edge into DECIDE.
- **Direct path:** fast RAM and MapROM go straight to `sdram_ctrl` through
  the `dp_*` port: posted writes, pair (32-bit) reads and writes,
  next-word prefetch, a speculative read alongside a data-cache lookup.
- **Bridge (top level):** retimes old-route cycles onto the 7 MHz grid for
  the motherboard; Chip RAM writes go through an 8-entry write buffer.
  The 7 MHz clock is sampled on both edges with a calibration that picks
  the stable one.
- **Timing classes** are in `scripts/check_timing.py`; the tightest are
  the 1T paths into the step decision (cache tag compare -> `step()`), and
  kernel -> logic (3T) since step 15.

## Gotchas already paid for

- **yosys turns a constant `1'bz` on an inout into a 0 driver.** Inputs on
  inout pins are ECP5 `BB` buffers under `ifdef YOSYS`; build.py refuses a
  netlist with inout bits tied to constants (`tied_ok` lists the two
  allowed ones). Verilator honours `1'bz`, so sims cannot catch this.
- **yosys merges identical registers**, `(* keep *)` or not. A deliberate
  copy needs a different power-on value or polarity (`k_clkena_lw2_n`,
  `fp_ac`, `fp_rsel_n`). Check that it exists: grep the synthesized json.
- **nextpnr's target frequency changes nothing** in this flow (12, 24 and
  86 MHz gave byte-identical routed designs). Only the netlist and the
  seed matter. A second clock buffer for the kernel was tried and dropped
  (branch `exp-kernel-clock-buffer`).
- **YoWASP cannot read files under /tmp**: worktrees and build folders go
  under /home/user.
- Do not run two sims at once in the same `sim/` folder (shared obj_dir).
  Use a git worktree for a build while you edit and simulate.
- `syn_useioff` cannot go on registers that are also read internally;
  pin registers in one I/O block must share CE/LSR nets.
- `pkill -f build.py` from a shell whose command line contains "build.py"
  kills that shell. Kill by PID.
- Verilator: `$display(cond ? "A" : "B")` prints a number (use if/else); a
  delayed continuous assign is inertial (use `always @(x) y <= #d x`);
  `defparam` into the DUT does not work (use a `` `define `` default, as
  `S15_DEFAULT`).
- A carry-chain equality compare is slower than `==` here (5.6 vs 4.7 ns).

## Current state (details and numbers: plans/README.md, docs/HISTORY.md)

- `main` = **v2.1** (steps 17 to 21, exp-router1, exp-22x and step 24):
  run-time 12x / 16x / 20x / 22x, PLLs fed from the board's 12x clock;
  runs on Glen's A500+ at all four speeds (the Frontier CPU timedemo ten
  times in a row at 22x). Released bitstream: step 24's seed 26 (the
  release source rebuilds it byte for byte).
- **The SDRAM data pins decide 22x** (step 23): their pad -> register
  paths are now rows in `check_timing.py` (longest <= 4.50 ns, shortest
  >= 1.55 ns, calibrated on hardware; `scripts/sdram_pins.py`). On v2.1
  about one seed in ten passes them; with step 26d's placed registers
  every seed does. `build.py` picks the passing seed with the lowest 22x
  ratio.
- **Steps 26b and 26c/26d run on Glen's board** (branch `step26c-calls`,
  not on `main`): fast branches, 32-bit pairs at 4n+2, and the SDRAM
  read registers pinned beside their pins (BEL attributes, X50): 4 of 4
  seeds pass the pins, so the pin rows no longer decide the seed.
  Frontier CPU timedemo +6.4% on v2.1.
- **Step 27 runs on Glen's board** (branch `step27-dpred`, on 26c): the
  data-read predictor (data-cache hits in 4 clocks), SysInfo +1.2%, AIBB
  +4%. Later: a calibrated 7 MHz sample point (`plans/later-7m-capture.md`,
  a 22x slip seen once).
- **Step 30 runs on Glen's board** (branch `step30-wpair4`, on 27): pair
  writes in 4 clocks, AIBB +4%; 1.57x at 22x. Next: step 31 (jump-target
  fetches from the kernel's address register, planned).
- **Step 31 runs on Glen's board** (branch `step31-early-fetch`, on 30):
  jump-target fetches in 4 clocks (kernel change 8, `addr_early`),
  SysInfo +2.4%; since v2.1 SysInfo +3.7%, Frontier CPU +8.7%.
- **Step 32 runs on Glen's board** (branch `step32-sdram-req`, on 31):
  SDRAM requests a clock sooner, caches off +8-9%; 1.62x at 22x. The 7 MHz
  capture slipped at 22x on steps 27 and 32 (red LED).
- **Step 34 runs on Glen's board** (branch `step34-decide`, on 32): the
  fetch hits' register terms folded a clock early (`ef_ok`, `fp_ok`); the
  same CPU, more margin (8 of 8 seeds, 1.638x at 22x). Step 33 (DELAYF
  input delay on the 7M pin) **failed**: Trellis cannot drive DELAYF's
  MOVE / DIRECTION, and the build with it crashed at 22x. Do not use
  DELAYF. The patched nextpnr is not reproducible run to run.
- **Steps 35a, 36, 37 run on Glen's board** (branch `step37-slip-tol`):
  7M move counters (+$F010-$F01A, speed 2.0; noise, no drift), step 36's
  restructure (robust to small additions), the 7M aligner re-locking
  only after 16 disagreeing edges. 22x clean (seed 9, 1.616x).
- Parked after measuring: burst cache fills (step 23, ~1%), untaken Bcc.s
  in 1 step (step 28, 0.6%). `step23-burst` holds the 24-counter perf
  build (`--perf`).
- What next, in order: `plans/README.md`, "The long plan" (one clock off
  SDRAM requests, a second posted write; kernel-step items with the
  instruction test suite). **Not** a deeper Chip RAM write buffer (step
  18: Chip RAM's own speed is the limit). New work branches from `main`.

## Licensing (unresolved; check before publishing anything new)

TG68K.C: LGPL-3.0. SD controller files: GPL-2.0-only (possibly
incompatible with LGPL-3.0 in one bitstream). base64_gateware has no
top-level licence (ask jbilander). Base64 hardware: CC BY-SA 4.0. No
licence chosen for Glen's own additions yet.
