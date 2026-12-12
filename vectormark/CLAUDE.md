# CLAUDE.md: VectorMark (Amiga 3D benchmark suite)

Briefing for Claude Code. **Keep it short.** Work in progress is in
`plans/` (start at `plans/README.md`), step history in `docs/HISTORY.md`
(once there is any), user documentation in `README.md`.

VectorMark (working title) is a benchmark suite for Amigas with a fast
68030, in the spirit of the late-90s PC 3D benchmarks: several genuinely
different 3D scenes timed in frames per second, feature tests (CPU
geometry, fill rates, chunky-to-planar, blitter, copper), a launcher
that runs from Workbench and lets you pick the tests, and a
non-scored demo sequence with music. OCS/ECS, with an AGA mode.

This folder is a separate project from the TG68 gateware that shares the
repository (`../tg68/`); nothing here depends on it.

## Owner and hardware

- Glen: electrical engineer, Amiga hobbyist, works on Windows. He tests on
  real hardware: an A500+ with the Base64 accelerator (TG68 68020 core at
  85-156 MHz, no FPU) and Kickstarts 1.3, 2.04, 3.1, 3.2.
  **Nothing counts as done until he has run it.**
- The suite targets "a fast 030": code is built with `-m68030` and runs on
  68020 and up. No FPU is assumed (fixed-point maths).

## How we work: one model plans, another builds

Same as the gateware project. `plans/README.md` is the index. A planning
session writes `plans/stepNN-name.md` (goal, background, the change in
order, tests, acceptance criteria, fallbacks, stop conditions). A building
session follows that plan in order, records results in the plan's log
section, and **stops and reports to Glen** instead of improvising when an
acceptance criterion cannot be met, a test fails in a way the plan does
not explain, or the plan is wrong.

## Hard rules

1. **100% original assets and code.** Every picture, mesh, texture,
   font, icon, sample and tune is made by a script in this repository
   (`tools/assets/`) or written as data in the source, and listed in
   `ASSETS.md` with its generator. No third-party code in the program
   (gcc's libgcc is linked: GPL with the runtime exception). No imported
   files, no "free" packs, no ripped data, no reconstructions of existing
   games or demos. The product name and texts must not use other
   companies' trademarks (do not call it "3DMark", "Amiga" may only
   describe the platform).
2. **No Kickstart, Workbench or other copyrighted Amiga files in git.**
   Glen's Kickstart 3.2.3 (A500/A600/A2000, 47.115) lives outside the
   repo at `/home/user/amiga-roms/kick323_a500.rom` (container only: if
   missing in a new session, ask Glen to attach it again; `--aros` uses
   FS-UAE's built-in AROS ROM, which runs our programs too).
3. Every change: `sh tools/run_tests.sh` passes, a test is added for new
   behaviour, and it is broken on purpose once to see the test catch it.
4. The emulator proves correctness (pictures, result files, no crash);
   **its speed numbers mean nothing** (FS-UAE is not cycle exact on a
   68030). Benchmark numbers come from Glen's hardware.
5. Benchmark code must not change its results between runs on the same
   machine: fixed scene scripts, no time-based randomness.

## Layout

```
src/os/        startup (crt0.s), OS call table (lvo.txt), runtime, takeover
src/hello/     step-0 smoke tests (chiptest: copper+blitter, cputest: vamos)
tools/         setup_env.sh, Makefile helpers: link.ld, elf2hunk.py,
               genstubs.py; uae_run.py (headless FS-UAE), run_tests.sh
test/          host-side test sources
plans/         roadmap and step plans
build/         outputs, not in git
```

## Commands

```
sudo bash tools/setup_env.sh                 # once per fresh container
make                                         # build/<program> hunk executables
sh tools/run_tests.sh                        # all automated tests
python3 tools/uae_run.py [--model ocs|ecs|aga] [--aros] [--shot x.png] build/chiptest
vamos -C 68030 build/cputest                 # CPU-only programs
hunktool info -v build/chiptest              # inspect a hunk file
```

## Toolchain notes (paid for already)

- Compiler: Ubuntu's `m68k-linux-gnu-gcc` 13, freestanding, `-m68030 -O2`.
  `tools/link.ld` gives each section its own base address and keeps the
  relocations; `tools/elf2hunk.py` turns the ELF into an Amiga hunk file
  (CODE, DATA, BSS, chip DATA, chip BSS, HUNK_RELOC32).
- Data the custom chips read goes in chip RAM: the `CHIP` / `CHIPBSS`
  attributes (types.h), or `AllocMem(MEMF_CHIP)`.
- OS calls: add a line to `src/os/lvo.txt` (library, name, LVO,
  registers, C prototype); genstubs.py makes the stub. Library bases:
  `SysBase` (crt0), `DOSBase`, `GfxBase` (rt.c).
- gcc's m68k ABI matches the Amiga's: d0-d1/a0-a1 scratch, int aligned to
  2. 64-bit multiply (`muls.l` to a register pair) is used freely: fine on
  020/030/040, trapped (slow) on a 68060.
- `crt0.s` and anything that runs before the CPU check must be plain
  68000 code.
- The Workbench start path cannot be tested here (no Workbench files):
  Glen tests it.
- FS-UAE writes `*.uaem` files next to files the Amiga creates; ignore them.
- In uae_run.py the program signals "picture is up" by writing
  `vmtest.ready`, and finishes by writing `vmresult.txt`.

## Current state

- Step 0 done (this session): toolchain, hunk converter, OS stubs, takeover,
  FS-UAE harness with Kickstart 3.2.3 (ECS A500+ and AGA A1200 configs) and
  AROS, vamos. `chiptest` and `cputest` pass; not yet run on hardware.
- Next: step 1, the framework (`plans/step01-framework.md`).
- Open decisions for Glen: listed in `plans/README.md`.
