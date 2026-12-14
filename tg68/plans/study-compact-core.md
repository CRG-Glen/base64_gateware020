# Study: a compact 68020 core (feasibility)

Status: **in progress** (from 14 December 2026; phase 1 done, phase 2 next). A study, not a step: it
answers one question with numbers, and changes nothing in the build. Branch
`study-compact-core`, from `main` (v2.2). Work happens in a new folder,
`tg68/study/core/`, and nothing in `rtl/` is touched.

## The question

Can a 68020 core written from scratch, microcoded with its control in
block RAM, be **much smaller** than TG68K.C, and what does it cost in
speed and in work?

This came out of a discussion after v2.2. On this FPGA, TG68K is about
three quarters of the logic. A smaller core would free room for a hardware
FPU. With a different bus contract it might even be faster per clock (see
the hypothesis below). If neither holds, the study ends cheaply and the
answer is "keep TG68K".

## Baseline (measured 14 December 2026, `main` = v2.2)

Standalone synthesis of the built netlist (`rtl/tg68/tg68_020_b1.v`, with
`synth_ecp5 -abc9 -noflatten -top tg68_020`):

| module | LUT4 | CCU2C | FF | LUT RAM (DPR16X4) | DSP |
| --- | --- | --- | --- | --- | --- |
| kernel (`tg68kdotc_kernel`) | 5,179 | 190 | 814 | 24 | |
| ALU (`tg68k_alu`) | 4,381 | 346 | 190 | | 10 |
| **core** | **9,560** | **536** | **1,004** | **24** | **10** |

v2.0's core was 8,317 LUT4 (`study-fpu-compact.md`); v2.2's speed work
added about 1,250.

Whole design, v2.2 (`build.py full`, stock yowasp nextpnr up to placement;
the release flow uses the patched nextpnr): **15,452 of 24,288 logic cells
(63%)**, 2,908 FF, 35 of 56 EBR, 10 of 28 DSP. v2.0 was 12,985 (53%). A
design of about 18k cells did not route (v2.0 handoff), so **only about
2-2.5k cells of headroom are left**: v2.2 used most of the room an FPU
(3-5k LUT4 estimated, `study-fpu-compact.md`) would have needed. That is
the practical reason for this study.

FPGA: LFE5U-25F, 24,288 logic cells, 56 EBR (18 kbit each), 28
MULT18X18D. In v2.0 21 EBR were free, and 18 DSPs.

How the core runs today: the adapter (`tg68_bus.v`) steps the kernel at
most once every 4 clocks (STEP = 4). The kernel is a **multicycle** path
with a 4T budget at 85-156 MHz. Most instructions take 1-2 steps (bench
c: 1.80 steps per instruction, step 38's log).

## The hypothesis worth testing

A microcoded core is usually called slower: it takes more micro-steps per
instruction. Here that isn't certain. TG68K spends **4 fabric clocks per
step** because its combinational step is about 4 clocks deep. A compact
core whose micro-op is **one fabric clock** (a short datapath:
register file, one adder, a result mux) would get 4 micro-ops for each
TG68K step. If a typical instruction needs no more than about 4-7
micro-ops (TG68K: 1.8 steps × 4 clocks ≈ 7 clocks), the compact core is
**not slower**, at the same clock.

This needs:
- a micro-op datapath that closes at the clock of 12x (85 MHz, 11.7 ns)
  for a minimum, and ideally at 22x (156 MHz, 6.4 ns);
- a bus interface other than TG68K's clkena contract. A new core wouldn't
  have a 4-clock step, so the adapter's step logic (`step()`, SETTLE,
  DECIDE) would change. The study only estimates this; it doesn't build
  it.

## Constraints a design must meet (for the record; the study checks them on paper)

- The 68020 user and supervisor ISA that TG68K implements today, including:
  bitfields, MULx.L/DIVx.L, CAS/CAS2, CHK2/CMP2, PACK/UNPK, the 020
  addressing modes (scaled index, memory indirect), MOVEC (VBR, CACR),
  format $0/$2/$B frames, and TRAP/TRAPcc/RTE/RTD. CALLM/RTM aren't
  needed: TG68K doesn't do them either.
- No coprocessor interface (F-line traps, as today).
- Rare instructions may go to an **emulation trap** only if the study
  shows real savings. In that case it must list which ones, and say what a
  program sees.
- The same caches, SDRAM path and bridge: only the core and the
  adapter's step logic would change.

## References

- The TG68K.C sources in `rtl/tg68/` (the behaviour that has to be
  matched) and `sim/isa_ref.hex` (its results).
- Motorola manuals (MC68020 User's Manual, M68000 Family Programmer's
  Reference Manual): the user keeps PDFs in `~/Devel/m68k-docs/`, outside
  the repo. **Never commit them.**
- Amiga Bootcamp (https://arisamiga.github.io/amiga-bootcamp/), useful
  for the Amiga side: the 68k CPU page (`01_hardware/common/m68k_cpu/`),
  exceptions and traps (`06_exec_os/exceptions_traps/`), cache management
  and the FPU (`15_fpu_mmu_cache/`), and 68k code generation patterns
  (`05_reversing/static/m68k_codegen_patterns/`, for what compiled code
  actually uses). Its AGENTS page is a style guide for that site's own
  articles, not for this repo. From it, keep Motorola hex syntax (`$DFF180`)
  in documents, and no Co-Authored-By lines (as `CLAUDE.md` says too).

## Phases (each one fits one model session; the log records each result)

Each phase ends with its numbers in the log here and a commit (Glen's
author identity, see `CLAUDE.md`). If a phase's **stop test** fails, the
study ends there with a report.

### Phase 1: architecture on paper

- Read the kernel and the ALU (`rtl/tg68/TG68KdotC_Kernel.vhd`,
  `TG68K_ALU.vhd`) for what the core must do, and `tg68_bus.v` for how
  it's driven today.
- Write `study/core/ARCH.md`:
  - **Datapath:** register file (16 × 32 in LUT RAM, or EBR with two
    read ports), one 32-bit ALU adder, an address adder (or one shared),
    a shifter (DSP multiply by 2^n, or a 5-stage barrel in LUTs: compare
    both), the multiplier in DSPs, an iterative divider.
  - **Microcode:** the word format (horizontal: fields that drive the
    datapath directly, to keep the decoding small), the sequencer (next
    address, branch on flags and on conditions, a call/return stack of
    1-2 entries for shared EA routines).
  - **Decode:** opcode → microcode entry through block RAM (e.g.
    `opcode[15:6]` = 1,024 entries in one EBR, plus a few LUTs for the
    low bits). Say how the EA mode and the size are dispatched.
  - **Effective addresses:** one microcode routine per mode, shared by
    all instructions.
  - Count the microcode: words per instruction group, and the total.
    That gives how many EBR.
- Estimate the micro-ops per instruction for bench op's list
  (`sim/gen_op.py`) and for bench c's mix (`sim/ophist.py`, `-DOPHIST`),
  then the expected clocks per instruction against TG68K's.
- **Stop test:** if the estimated micro-ops make bench c slower than
  TG68K by more than 30% at the same clock, report that before going on.

### Phase 2: datapath and sequencer in RTL, synthesized

- `study/core/`: Verilog for the datapath, the sequencer and the decode
  ROM with **placeholder** microcode (any contents: synthesis must not
  be able to optimise the ROMs away, so they are EBR initialised from a
  file).
- Synthesize standalone (`synth_ecp5 -abc9`) and place and route it
  standalone with `yowasp-nextpnr-ecp5` (stock, `--25k --package
  CABGA256`) at 85 and 156 MHz, a few seeds. Record LUT4, FF, EBR, DSP,
  and the worst micro-op path in ns.
- **Stop test:** datapath + sequencer over **60% of TG68K's 9,560 LUT4**
  (that is, over about 5,700), or a micro-op that doesn't close at 85 MHz
  on any seed: report and stop. Both numbers are the study's main result,
  so this is the phase that matters most.

### Phase 3: microcode for a subset, run against TG68K's results

- Microcode for the 68000 integer core: MOVE, MOVEA, the ALU group
  (ADD/SUB/AND/OR/EOR/CMP, immediate and quick forms), LEA/PEA, Bcc,
  DBcc, BRA, BSR, JSR, JMP, RTS, CLR, TST, EXT, SWAP, LSx/ASx/ROx, all
  68000 addressing modes.
- A small Verilator bench with a plain memory model (1-clock memory),
  which runs `gen_isa.py`'s cases for those forms (`--only`) and compares
  the result blocks against TG68K's (`run.sh isa` with `ISA_REF=1` on
  `main` makes the reference for the same seed and forms).
- Record: cases equal / differ, clocks per instruction for the subset
  (the bench counts them), and the size again (real microcode now).
- **Stop test:** more than a few differences that the phase can't fix.

### Phase 4: report

- Extrapolate to the full 68020 from phase 3: microcode words, size,
  clocks per instruction on bench c's mix.
- What the adapter would need (a new step contract), roughly.
- The work left, in sessions: the rest of the ISA, exceptions and
  interrupts, the bus contract, the full benches, hardware testing.
- A recommendation: go on (and with what goal: FPU room or speed), or
  keep TG68K. Plus a short summary for Glen, who decides.

## What not to do

- Don't change `rtl/`, the build, or any bench the regression uses.
- Don't push, open a PR, or contact Glen: the user decides what to show
  him.
- Don't seed-hunt to pass phase 2's stop test: a micro-op that needs
  luck to close at 85 MHz is a fail.

## Log

- **14 December 2026, phase 0 (baseline):** the core table above.
- **14 December 2026, phase 1 (architecture on paper): stop test
  passed.** `study/core/ARCH.md`, with the clock model in
  `study/core/uop_model.py`. Everything below is an estimate.
  - Measured first on `main`: bench c is 7,382 instructions, 12,531 steps
    (1.70 each, not 1.80: that was before step 38), 51,888 clocks (7.03
    each), which is 4.14 clocks a step. bench op as in ARCH.md 7.2.
  - Architecture: a 32 x 32 LUT-RAM register file with two read ports, an
    ALU adder and a separate address adder, a LUT barrel shifter (the DSP
    one is the fallback for size), 4 DSPs, a radix-2 divider on the ALU
    adder, a fetch unit with a three-word queue. Microcode 1,024 x 72 in
    4 EBR with the output register as the microinstruction register (so
    jumps have a delay slot); a decode ROM on `opcode[15:6]`, 1,024 x 36
    in 2 EBR, which also gives the ALU function, so one routine serves a
    whole group; the EA mode picks the first microcode address directly.
    About 470 microcode words counted, 550 with unfilled delay slots.
    **6 EBR** (21 free).
  - Clocks on bench c's mix: 1.33 micro-ops an instruction; **2.06
    clocks** as designed (model A), **2.60** cautious (B: one more clock
    on every read, store and refill), **3.60** pessimistic (C: also one
    lost clock on every instruction), 5.20 if the micro-op needs two
    clocks (D). TG68K: 7.03. The stop-test limit is 9.14.
  - Size: the blocks add up to about 2,500 LUT4 (1,000 counted, 1,500
    guessed); planned with a factor of 1.4 to 1.8: **3,500 to 4,500 LUT4,
    37% to 47% of 9,560**, 32 DPR16X4, 4 DSP. Phase 2's limit is 5,700.
  - Emulation traps: not worth it. The rare instructions (CAS, CAS2,
    CHK2, MOVEP, PACK, UNPK, 64-bit multiply and divide, bitfields) are
    125 microcode words in block RAM and about 180 LUT4.
  - The open risk, and phase 2's job: the one-clock micro-op counts to
    10.4 ns against 11.75 ns at 12x. Every clock number above assumes it
    closes.
  - References used: MC68020UM section 8 (the 68020's cache-case clocks
    beside each estimate), table 6-5 (TG68K's frames are formats $0 and
    $2 as there; its bus error frame is its own), 4.3.1; M68000PRM for
    the flags and the opcode map. The Amiga Bootcamp pages were not
    read.
