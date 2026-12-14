# Study: a compact 68020 core (feasibility)

Status: **all four phases done** (14 December 2026), and the user decided
to go on stage by stage: **stage A1 is done** (the log's last entry), A2
is next. The study's result, in one
line: about half of TG68K's size and 0.62 of its clocks on bench c, with
11 to 17 sessions of work left before it could ship. The report is at the
end of this file ("Phase 4: the report"), the adapter design in
`study/core/ADAPTER.md`. Phase 2's stop test failed on timing (the
one-clock micro-op does not close at 85 MHz);
**on 14 December 2026 the user decided to go on with the two-clock
micro-op** (ARCH.md's model D), which closes. A study, not a step: it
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
- Added for phase 3 by the user (14 December 2026): the micro-op is two
  fabric clocks, and the RTL is built for that. The phase's real question
  is clocks per instruction, measured. A second stop test: if the subset
  is **slower than TG68K** on the same instructions, say so plainly: that
  ends the speed case.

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
- **14 December 2026, phase 2 (RTL, synthesized and routed): stop test
  FAILED on timing, passed on size.** RTL in `study/core/rtl/` (11
  modules, `cc_core` on top, `cc_wrap` for place and route). The microcode
  and decode ROMs hold **placeholders** (pseudo-random, fixed seed,
  `scripts/gen_mem.py`): this core does not execute anything yet.
  Reproduce: `sh study/core/scripts/synth.sh && sh study/core/scripts/pnr.sh`
  (outputs in `build/study_core/`). yowasp-yosys 0.70 `synth_ecp5 -abc9`,
  yowasp-nextpnr-ecp5 0.11.1 `--25k --package CABGA256 --speed 6 --placer
  static --router router1`.
  - **Size.** The same RTL synthesized three ways:

    | | LUT4 | CCU2C | FF | DPR16X4 | EBR | DSP |
    | --- | --- | --- | --- | --- | --- | --- |
    | core, hierarchy kept (how the 9,560 was measured) | 4,243 | 180 | 983 | 32 | 6 | 4 |
    | core, flattened | 3,893 | 180 | 975 | 32 | 6 | 4 |
    | in the wrapper, flattened (the routed netlist; the wrapper is about 40 LUT4, 181 FF) | 3,757 | 180 | 1,156 | 32 | 6 | 4 |
    | TG68K v2.2 | 9,560 | 536 | 1,004 | 24 | 0 | 10 |

    abc9 moves the LUT count by several percent between runs of the same
    logic (earlier builds of this RTL: 3,634 to 4,025 flattened), so the
    result is **3,600 to 4,250 LUT4, 38% to 44% of TG68K**, against the
    limit of 5,700. The wrapper netlist is within 4% of the core alone.
    Routed: 4,403 logic cells of 24,288. Also 1,030 to 1,310 PFUMX and
    400 to 540 L6MUX21 (free: they are in the slices).
  - Per block (hierarchy kept), LUT4 / CCU2C / FF: ALU with A, B and
    result muxes 1,468 / 17 / 0; shifter 1,046 / 3 / 43; address unit 414
    / 18 / 0; sequencer and ROMs 294 / 24 / 294 (6 EBR); fetch 223 / 32 /
    113; top-level glue (register numbers, field decodes) 183; bus-side
    160 / 16 / 105; MOVEM and bitfield mask 158 / 29 / 30; flags and SR
    127 / 0 / 78; multiplier and divider 100 / 41 / 320 (4 DSP); register
    file 70 (32 DPR16X4).
  - **Timing.** Worst register-to-register path, all inside the core
    (none through the wrapper). `--freq 85.13` and `--freq 156.07` gave
    identical routed designs, as elsewhere in this project:

    | seed | Fmax MHz | path ns | logic | routing | path |
    | --- | --- | --- | --- | --- | --- |
    | 1 | 55.42 | 18.04 | 3.58 | 14.46 | IR -> register number -> LUT RAM -> A/B mux -> adder -> result mux -> LUT RAM write |
    | 2 | 54.16 | 18.46 | 4.08 | 14.38 | microinstruction register -> the same |
    | 3 | 53.44 | 18.71 | 3.68 | 15.04 | the same |
    | 4 | 56.69 | 17.64 | 3.58 | 14.06 | the same |

    Budget at 12x: 11.75 ns. **The one-clock micro-op misses by 5.9 to
    7.0 ns on every seed (1.50 to 1.59 times the budget).** At 22x (6.41
    ns) it is 2.75 to 2.92 times.
  - Where: ARCH.md 3.7 counted 10 levels; there are 14 to 16, and the
    routing is 80% of the delay. By stage (seed 4 of the first build):
    register number select 3.0 ns (estimate 1.1), read and operand mux
    5.9 (3.2), result and write mux 6.5 (2.5). Table in ARCH.md 12.
  - It is not one path. Three timing probes (parameters, not working
    pipelines; 4 seeds each): register file read ports registered
    (`OPREG=1`): 16.4 to 18.1 ns, now the shifter -> result mux ->
    register file and the decode ROM -> microcode ROM address; write port
    registered too (`OPREG=2`): 16.8 to 18.0, decode ROM -> microcode ROM
    address (logic 8.4 ns: the EBR's clock-to-output); decode ROM and
    shifter output registered as well: **15.1 to 15.8 ns**, operand
    register -> B mux -> adder -> result mux -> register, and result
    register -> zero detect -> condition -> microinstruction register.
    So no amount of pipelining of this datapath gives a 1T micro-op at 85
    MHz: the execute stage alone is 1.3 times the budget.
  - **The restructuring ARCH.md needs: the two-clock micro-op** (model
    D), the whole core a 2T block enabled every second clock. As built
    it closes: 18.71 ns worst against 23.5 ns, all 4 seeds, 4.8 ns to
    spare; 1.46 times the budget at 22x (v2.2 ships at 1.64). On paper
    that is 5.2 clocks an instruction on bench c against TG68K's 7.03
    (1.35 times faster, not 2.7), with about 5,300 to 5,900 LUT4 freed.
    ARCH.md has a dated correction and section 12.
  - Differences from ARCH.md (listed there): the microcode word is 72
    bits; wider A, B and result muxes; an `ext` register for extension
    words; a redirect costs 4 slots (model B's); MULx.W 3 micro-ops; ROX
    one bit a micro-op; BCD correction a micro-op of its own.
  - Not done: the DSP shifter cross-check (size is not the problem), and
    no simulation (Verilator lint only: the placeholders run nothing).
  - For phase 3, if the planner goes on with 2T: the clocks-per-
    instruction number is now the whole case (5.2 against 7.03 leaves
    little room: at model C's overheads times two it is 7.2, level with
    TG68K), so measure it early; the real microcode decides whether the
    wide muxes can shrink; the adapter side (cache answer inside a 2T
    step) is still unmeasured.
- **14 December 2026, phase 3 (microcode for the subset, run against
  TG68K): both stop tests passed.** The user chose the two-clock micro-op
  after phase 2. Everything is in `study/core/`: `rtl/` (rebuilt for two
  clocks), `ucode/` (the microcode source `ucode.u`, the decode rows
  `decode.py`, the assembler `uasm.py`), `sim/` (the bench `tb_cc.sv`,
  `run.sh`). Reproduce, from `tg68/`: `sh study/core/sim/run.sh isa 1 12`,
  `... c`, `... op` (`DLAT=2 FLAT=2` for the latency), then
  `sh study/core/scripts/synth.sh && sh study/core/scripts/pnr.sh`.
  Outputs go to `build/study_sim/` and `build/study_core/`; nothing under
  `sim/` or `rtl/` is touched (the TG68K reference is built from those
  sources into the build folder).
  - **Results equal to TG68K's.** `gen_isa.py --only` with the subset's
    forms (`sim/isa_forms.txt`), seeds 1 to 4, 12 variants: 5,808 cases,
    **4,709 equal, 0 differ**, 1,099 outside the subset and not compared
    (their text has TRAP, CHK, a multiply or divide, or a 68020
    memory-indirect or `(bd,An,Xn)` mode; the core takes the illegal
    instruction vector on those and the test goes on). The first complete
    run already had no differences; one sequencer bug was found before it
    (below). Four microcode mutants (the shifts' flags, ADDA.W's sign
    extension, ROXx's X, the index register), one on top of the other,
    added 118, 2, 45 and 56 differences.
  - **bench c runs whole on the soft core**: the same binary and loader
    (`sim/test_c.s`, `bench_c.c`), both checksums right ($05364511,
    $61FEF797), and the timed pass is the same 7,382 instructions.
  - **Clocks per instruction, measured** (fabric clocks; "latency" is the
    memory model's clocks from an address to its data, the same on the
    fetch and data ports):

    | bench c, timed pass | clocks | per instruction | against TG68K |
    | --- | --- | --- | --- |
    | TG68K v2.2 (its own caches and SDRAM) | 51,888 | 7.03 | 1.00 |
    | soft core, latency 1 | 31,292 | **4.24** | 0.60 (1.66 times faster) |
    | soft core, latency 2 (today's cache hit: RAM read, then compare) | 32,258 | **4.37** | 0.62 (1.61 times) |
    | soft core, latency 3 | 39,722 | 5.38 | 0.77 |
    | soft core, latency 4 | 40,688 | 5.51 | 0.78 |
    | phase 1's paper model D | | 5.20 | 0.74 |
    | one-clock micro-op, latency 1 (does not close: for the record) | 16,129 | 2.19 | 0.31 |

    1.68 micro-ops an instruction (the model said 1.33: it left out the
    empty micro-ops after a redirect). Latencies 1 and 2 cost the same
    inside a two-clock micro-op, but for a long that is not aligned to
    its word pair (two reads). A tried refill that counts the words
    leaving the queue gave 4.17, and was taken out for its path (below).
  - bench c by kind, latency 2, against TG68K (`sim/ophist.py` on both):

    | kind | count | TG68K clocks each | soft core | ratio |
    | --- | --- | --- | --- | --- |
    | bcc | 1,133 | 8.0 | 6.1 | 0.76 |
    | move.b mem to reg | 824 | 9.0 | 6.0 | 0.67 |
    | addq reg | 839 | 4.1 | 2.1 | 0.53 |
    | move.l reg to mem | 360 | 8.9 | 3.6 | 0.41 |
    | move.b reg to mem | 300 | 8.2 | 4.0 | 0.49 |
    | add, cmp reg to Dn | 1,100 | 4.0 | 2.0 | 0.50 |
    | move.l mem to reg | 228 | 9.7 | 8.0 | 0.83 |
    | move.l mem to mem | 132 | 15.7 | 11.5 | 0.73 |
    | jsr | 109 | 16.1 | 12.2 | 0.75 |
    | movea.l mem | 132 | 11.2 | 6.4 | 0.57 |
    | rts | 109 | 13.5 | 12.9 | 0.95 |
    | moveq | 348 | 4.0 | 2.0 | 0.50 |
    | addq mem | 36 | 30.6 | 9.3 | 0.30 |
    | the other 30 kinds | 1,444 | 6.2 | 3.5 | 0.56 |

    Two of the 46 kinds are slower than TG68K's: MOVEM to registers
    (29.7 against 27.5) and the register shifts (4.1 against 4.0).
  - bench op (`sim/gen_op_cc.py`: `gen_op.py`'s list without what the
    subset has not got; the same at latency 1 and 2), clocks, soft core
    against TG68K: register operations 2 against 4; shifts 4 against 4;
    `move.l (a0),d1` 6 against 9; `move.l 4(a0),d1` 6 against 13;
    `move.l d1,(a0)` 4 against 8.4; `move.l (a0),4(a0)` 8 against 17;
    `addq.l #1,(a0)` 8 against 17; `lea 4(a0),a1` 3.6 against 8; a branch
    not taken 2 against 8, **taken 8 against 8**; `jsr (a2)` + `rts` 22
    against 25; `dbra` taken 10 against 12; 15-register MOVEM out and in
    160 against 171; **`mulu.l d2,d1` 12 against 8** (the only slower
    one). The list's sum: 397 against 521 (0.76; without MOVEM 0.68).
  - The ISA test's own instructions (not its harness; `sim/isa_cpi.py`,
    seed 1, 1,280 instructions, the ROXx loops and every addressing
    mode among them): 6.8 clocks each at latency 1, 7.0 at 2, 8.3 at 3.
    There is no TG68K number to set beside that: `tb_isa.sv` runs TG68K
    from a cold cache on a 68000-style bus (45 clocks an instruction).
  - **Stop tests.** Differences the phase could not fix: none. Slower
    than TG68K on the same instructions: no (0.60 to 0.62 of its clocks
    on bench c, 0.76 on bench op's list; still 0.78 at latency 4).
  - **Size, with the real microcode** (yosys 0.70 `synth_ecp5 -abc9`):

    | | LUT4 | CCU2C | FF | DPR16X4 | EBR | DSP |
    | --- | --- | --- | --- | --- | --- | --- |
    | core, hierarchy kept | 4,633 to 4,688 | 201 | 1,062 | 32 | 6 | 4 |
    | core, flattened | 4,222 to 4,428 | 200 | 1,048 | 32 | 6 | 4 |
    | phase 2 (placeholders, one clock) | 3,893 / 4,243 | 180 | 975 | 32 | 6 | 4 |
    | TG68K v2.2 | 9,560 | 536 | 1,004 | 24 | 0 | 10 |

    **4,200 to 4,700 LUT4, 44% to 49% of TG68K** (limit 5,700); two
    builds of nearly the same RTL were 4,222 and 4,428 flattened. The
    muxes did **not** shrink: the ROMs are opaque to synthesis, and the
    A, B and result muxes are as wide as in phase 2. The core grew by
    about 400: sequencer 538 (294 in phase 2: the dispatch plan below),
    shifter 1,194 (1,046: ROXx stepping), multiplier 203 (100: the
    signed high half in logic), address unit 473 (414), fetch 221,
    ALU 1,296 (1,468). Microcode: 237 words written, 492 of 1,024 with
    the unused table slots; 713 of 1,024 decode rows used.
  - **Timing, two-clock micro-op** (the wrapper clocked at the micro-op
    rate, the core without its clock enable: the divided-clock form,
    which nextpnr times by itself; target 42.56 MHz = 23.5 ns at 12x):

    | seed | Fmax MHz | path ns | path |
    | --- | --- | --- | --- |
    | 1 | 49.34 | 20.27 | decode ROM -> dispatch -> microcode ROM address |
    | 2 | 51.53 | 19.41 | decode ROM -> dispatch -> return address register |
    | 3 | 52.84 | 18.92 | microinstruction register -> register file write |
    | 4 | 53.65 | 18.64 | decode ROM -> dispatch -> microcode ROM address |

    **Closes on all four seeds, 3.2 to 4.9 ns to spare** (phase 2: 18.71
    worst). At 22x (12.82 ns) it is 1.45 to 1.58 times the budget (v2.2
    ships at 1.64). 5,303 logic cells routed. The refill that counted
    the leaving words made decode ROM -> dispatch -> fetch address the
    worst path at 20.2 to 21.1 ns, ending at a port; it was dropped.
  - **What was built** (ARCH.md section 13 has it): every register of
    the core is enabled every second clock, and the ports change and are
    sampled only then. The sequencer sets a three-deep plan at dispatch,
    so no micro-op is spent going from an EA routine to the execute
    routine or to the next instruction; a memory operand is EA micro-op,
    one wait, execute micro-op (6 clocks), and a store is one micro-op
    with the write posted. Only a micro-op that uses the read data or
    starts an access waits for the access in flight. A redirect costs
    three empty micro-ops (fetch, decode ROM, microcode ROM): a taken
    branch is 8 clocks, level with TG68K's.
  - The one bug found by the test: MOVE with a memory source and a
    destination that has extension words. Those words were taken by the
    EA routine's micro-op, in the same micro-op as the early dispatch,
    which then decoded a displacement as an opcode. They are now taken
    a micro-op earlier into a register of their own (`dx`).
  - Beyond the plan's list, because the test harness or bench c needs
    them: MOVEM, MOVE to CCR, MOVE from SR, MOVEC to CACR, RTE (format
    $0), NOP, the illegal instruction exception; EXTB, Scc Dn, ADDX and
    SUBX Dn, MULx.L (32 and 64 bit, source Dn or #imm), and two
    full-format modes, `(bd.l,An,Xn)` and `(bd.l,Xn)`, as a source.
  - **Not done, and what the numbers do not cover:**
    - The memory is a model: every access answers after the latency,
      and a write never waits. The adapter (cache miss, SDRAM, Chip RAM,
      the write queue) is not there; TG68K's 7.03 has all of it, with
      bench c hitting nearly every time.
    - Timing is of the divided-clock form. As a clock enable there is
      one more path, the phase register to every enable, in one clock;
      not measured.
    - No interrupts, no user mode (one stack), no exception but illegal
      instruction (VBR taken as 0), MOVEC only to CACR, no byte
      adjustment on A7, no V on the 32-bit MULx.L, MOVEM with its own
      address register in the list not checked. A full-format extension
      word other than the two forms is refused (illegal instruction).
    - The microcode word (72 bits) and the decode word (36) are both
      full; the privilege bit is in the decode word but nothing uses it.
  - Where the clocks go on bench c, for phase 4: taken branches, calls
    and returns are 30% of the clocks, and the three empty micro-ops
    after a redirect are the reason (fetching a Bcc's target when the
    Bcc is dispatched would take two of them away: about 10% of bench
    c, an estimate). Loads are 27%: the wait micro-op is there because the data is registered
    before it is used. Shifts are two micro-ops and MULx.L six, where a
    two-clock micro-op has room for less. The barrel shifter is a
    quarter of the core's LUTs (the DSP shifter of ARCH.md 3.4 was not
    tried).
  - Next: phase 4, the report. The inputs it has now: 4,200 to 4,700
    LUT4 against 9,560; 4.2 to 4.4 clocks an instruction against 7.03 on
    bench c with an idealised memory; 237 microcode words written so
    far (ARCH.md 8.1 counted 473 for the whole set); and the adapter
    side, which is still an outline (ARCH.md section 10) and is the
    largest unknown.
- **14 December 2026, phase 4 (the adapter and the report).**
  `study/core/ADAPTER.md` has the adapter; the report is the next
  section. What was measured for it:
  - **bench c with the adapter's latencies** (`tb_cc.sv +amodel=1`: the
    two caches, the SDRAM's open rows, posted writes, the bus): **31,972
    clocks, 4.33 an instruction** (flat latency 2: 4.37; TG68K 7.03).
    With a 4-clock data-cache hit 4.88, every hit in 4 clocks 5.32, the
    SDRAM 2 clocks slower 4.35. Caches off: 7.13 to 8.83 against TG68K's
    14.2 (its `NOCACHE` run: 104,832 clocks). The model's data cache
    misses the same 52 reads in the timed pass as TG68K's does.
  - **The cache hit inside the micro-op, routed** (`rtl/cc_wrapc.v`, the
    core with 16 block RAMs of cache and the tag compares on its ports,
    `scripts/pnr_cache.sh`): 21.08 to 22.12 ns against 23.5, all four
    seeds; the longest path is cache RAM -> compare -> fetch unit -> next
    fetch address -> cache RAM. 1.64 to 1.73 times the budget at 22x
    (v2.2 ships at 1.638).
  - **The clock-enable form, routed** (`-DCC_PHCLK`, `scripts/pnr_ce.sh`):
    phase register -> every enable 6.57 to 7.96 ns against 11.75; the
    two-clock paths 18.79 to 19.78 ns against 23.5; all four seeds. For
    this `run` in `cc_core.v` was split into `go` (no phase in it, for
    data paths) and `run` (enables only); the ISA cases and bench c's
    clocks did not move.
  - **Today's adapter alone** (`tg68_bus.v` with the kernel a black box,
    outputs in `build/study_adapter/`): 1,805 LUT4, 960 FF; 1,308
    without the three predictors; 1,150 without the later step extras.
  - New core ports: `d_addr_n` (built), and on paper `f_need`,
    `f_berr`, `d_berr`, `fc`.
  - Not done: no adapter RTL, no Chip RAM bench for the soft core, the
    bus error path.

- **14 December 2026, stage A1 (the format, privilege, exceptions):
  done; every check passed.** Design and the TG68K differences:
  `study/core/ARCH.md` section 14. Reproduce, from `tg68/`:
  `sh study/core/sim/run.sh isa <seed> 12`, `... sup <seed> 60`,
  `python3 study/core/sim/mutants.py`, `AMODEL="+amodel=1" sh
  study/core/sim/run.sh c`, then `sh study/core/scripts/synth.sh && sh
  study/core/scripts/pnr.sh` (and `pnr_ce.sh`).
  - **Built.** Microcode ROM 2,048 x 90 bits and decode ROM 1,024 x 54
    (88 and 39 bits used; 11 block RAMs in the synthesized core, 6 in
    phase 3); a
    constant field and a write-port register field in the word; `.float`
    routines that the assembler packs into gaps. User and supervisor mode
    with USP and one supervisor stack; the privilege check at dispatch
    and in a micro-op; one frame builder (formats $0 and $2, the vector
    through VBR) for illegal, privilege, trace, zero divide, CHK, TRAPV,
    TRAPcc, TRAP #n, line A and line F; RTE; MOVE to and from SR, MOVE
    from CCR, ANDI / ORI / EORI to SR and to CCR, MOVE USP; MOVEC both
    ways for SFC, DFC, CACR, USP, VBR, CAAR, MSP, ISP; CHK.W and CHK.L;
    RTR and RTD (they came for six words). 493 microcode words (237 in
    phase 3), 692 of 2,048 addresses, the last at $32C.
  - **A7: the register file's A7 is the stack pointer of the current
    mode, the other one is in bank 1, and the microcode moves them when S
    changes** (two micro-ops in the exception entry from user mode, two
    after a write of SR that clears S). Chosen over selecting the entry by
    S in the register number path, because that path is the first stage
    of the core's longest one and this way adds no logic to it. It costs
    four micro-ops in a trip from user mode through an exception and
    back.
  - **Results equal to TG68K's.**

    | test | seeds | cases | equal | differ | outside the subset |
    | --- | --- | --- | --- | --- | --- |
    | `run.sh isa` (gen_isa.py, `isa_forms.txt`), 12 variants | 1 to 8 | 12,288 | 10,116 | 0 | 2,172 |
    | the same, seeds 1 to 4 (phase 3: 5,808 cases, 4,709 equal) | 1 to 4 | 6,144 | 5,052 | 0 | 1,092 |
    | `run.sh sup` (the new `sim/gen_sup.py`), 60 variants | 1 to 8 | 6,240 | 6,240 | 0 | 0 |

    Newly covered forms of gen_isa.py: `trap` (TRAP #n, TRAPV, TRAPcc,
    ILLEGAL), `chk.w`, `chk.l`, `move ccr/sr`, `andi/ori/eori ccr`,
    `rtr`, `rtd`: 84 cases a seed; and `bcc.s+trap`, which was in the
    list but had its cases left out by their text (TRAP, CHK, a divide
    by #0). All earlier forms are in the same runs and still equal. "Outside" is as before: a
    multiply or divide (but a divide by #0), or a 68020 memory-indirect
    or `(bd,An,Xn)` mode.
    gen_isa.py stays in supervisor mode and its handler records two
    words, so user mode, the frames' contents, trace, RTE's formats and
    MOVEC needed a test of their own: `gen_sup.py` makes a program of the
    same shape, run on TG68K by `tb_isa.sv` unchanged, whose handlers
    copy every frame and USP into the compared memory. 13 kinds: SR
    written (MOVE, ANDI, ORI, EORI) and read, CCR written, the 19
    privileged instructions in user mode, user mode's own stack, every
    cause from user and from supervisor mode, RTE from hand-built frames
    of all 16 format numbers to either mode, trace (over straight code,
    Bcc, BSR / RTS, JMP, DBcc, traps, writes of SR; T set by MOVE, ORI or
    RTE; in both modes), MOVEC (every register, unknown numbers, VBR
    moved to a second vector table and an exception taken through it),
    RTR and RTD, CHK, the zero divide.
  - **What the comparison found** (all fixed): ANDI / ORI / EORI to CCR
    in user mode changed the stack pointers (the microcode took "S is 0
    after the write" for "S was cleared"; now a flag for the 1 to 0
    change); line F is not one vector on TG68K (below); CHK's flags
    without the trap. One fault was the test's: an instruction after the
    case that set N hid CHK's flags, on both cores.
  - **Mutants** (`sim/mutants.py`: one change each, both tests): 21, all
    caught. Frame builder 4 (no format in the format word; SR pushed
    after S and T changed; no address in the format $2 frame; VBR not
    added), the two stacks 2, the privilege check 3 (in the micro-op, at
    dispatch, the register write not held back), RTE's format check 2
    (never $2, always $2), trace 3, SR 2, MOVEC 2, CHK, TRAPV, the zero
    divide's flags. The first run missed three, and both reasons were the
    tests': `cc_cmp.py` passed a run that had stopped early (four of the
    mutants stop the program before its end; a short result file is a
    failure now), and 30 random picks among the privileged instructions
    did not show a register written in user mode (they are taken in turn
    now, and it shows).
  - **Where the core follows TG68K and not the 68020** (table in ARCH.md
    14.6): M and T0 are stored and do nothing, and an exception leaves
    them as they are; one supervisor stack, with MOVEC MSP / ISP / CAAR
    accepted, reading 0; **no format error: RTE takes every format but $2
    as $0**; CHK sets N and Z from Dn and clears V and C whether it traps
    or not; the zero divide sets Z and clears N, V and C; on line F,
    cpSAVE and cpRESTORE with an addressing mode they allow are the
    privilege violation in user mode, and cpRESTORE d16(An) of
    coprocessors 1 and 2 is an illegal instruction in supervisor mode.
  - **Size** (yosys 0.70 `synth_ecp5 -abc9`; phase 4's commit synthesized
    again today beside it, because abc9 moves between runs):

    | | LUT4 | CCU2C | FF | DPR16X4 | EBR | DSP |
    | --- | --- | --- | --- | --- | --- | --- |
    | stage A1, flattened | **4,422** | 215 | 1,071 | 32 | 11 | 4 |
    | stage A1, hierarchy kept | 5,117 | 214 | 1,086 | 32 | 11 | 4 |
    | phase 4's commit today, flattened / hierarchy kept | 4,550 / 4,658 | 201 | 1,048 / 1,062 | 32 | 6 | 4 |
    | stop point 1's limit | 5,700 | | | | | |

    By block with the hierarchy kept (phase 4's in brackets): ALU 1,660
    (1,296), shifter 1,194 (1,194), sequencer 553 (538), address unit 473
    (473), flags and SR 227 (139), top-level glue 225 (231), fetch 221
    (221), multiplier 203 (203), MOVEM and bitfield mask 162 (164), bus
    side 129 (129), register file 70 (70). The two ways of counting
    disagree about this stage: flattened it is 128 LUT4 smaller than
    phase 4's, with the hierarchy kept 459 larger, and 364 of those are
    in the ALU, which gained two inputs on its B mux (the vector offset,
    and CCR or MOVEC's small registers), one bit on a third, and nothing
    else. I did not find
    out why the kept-hierarchy mapping takes that so badly. Both are
    under the limit; the flattened number is the one the routed design
    has (5,397 logic cells routed; phase 3: 5,303).
  - **Timing at 12x, four seeds** (stock yowasp nextpnr, static placer,
    router1):

    | seed | divided-clock form, ns (budget 23.5) | clock-enable form: two-clock paths, ns (23.5) | phase -> enable, ns (11.75) |
    | --- | --- | --- | --- |
    | 1 | 19.73 | 20.91 | 7.91 |
    | 2 | 20.90 | 19.49 | 7.13 |
    | 3 | 19.85 | 18.62 | 8.18 |
    | 4 | 20.96 | 19.65 | 7.85 |

    **Closes on every seed in both forms, 2.5 to 4.9 ns to spare**
    (phase 3: 18.64 to 20.27, phase 4's enable form 18.79 to 19.78 and
    6.57 to 7.96). The longest path in the divided-clock form is, on all
    four seeds, decode ROM -> dispatch (the words to take) -> the fetch
    queue's next head -> decode ROM address, 13 levels with 8.85 ns of
    logic (the block RAM's clock to output is most of that). The trace
    dispatch added one term there (it takes no word). At 22x (12.82 ns)
    the divided-clock form is 1.54 to 1.64 times the budget (phase 3:
    1.45 to 1.58); v2.2 ships at 1.638, and two of the four seeds are now
    level with that. 12x is not in question; 22x has no margin left to
    give to stages A2 to A4.
  - **bench c, timed pass: unchanged to the clock.** With the adapter
    model (`+amodel=1`) 31,972 clocks, **4.330 an instruction** (phase
    4: 31,972); flat latency 1: 31,292 (4.238); latency 2: 32,258
    (4.369); 1.677 micro-ops an instruction; both checksums right. bench
    op's list: 396.5 clocks against TG68K's 520.9 (0.76, as before).
    Nothing in bench c writes SR or takes an exception in the timed
    pass, so this shows only that the common paths did not move.
    Counted from the microcode, not measured: an exception is 11 to 14
    micro-ops and a refetch (three or four writes and a read among
    them), RTE 14 to 16 and a refetch, MOVE to SR 5 and a refetch.
  - **Stop point 1's limits, as of now:** under 5,700 LUT4: yes (4,422
    flattened, 5,117 with the hierarchy kept); closes at 12x on every
    seed: yes; bench c under 5 clocks an instruction: yes (4.33).
  - **Not done, and left as it was:** interrupts and the spurious
    interrupt (`irq_pend` is still unused: A2), bus and address error
    (no ports yet), STOP and RESET (privileged already, otherwise still
    illegal), the divider (a divisor that is not 0 is still an illegal
    instruction), the byte adjustment on A7. `tg68/sim` and `tg68/rtl`
    are untouched; nothing was pushed.
  - **For A2:**
    - An interrupt belongs beside trace in `cc_seq.v`: `exc` is "this
      dispatch is an exception's", it takes no word, IPC gets the last
      instruction's address (`opc1`) and PC is the next instruction.
      `irq_pend`, `M_IPL` and `M_VECI` are in `cc_flags.v` from phase 2,
      never run. Entry points are fixed addresses ($010 ILL, $012 PRIV,
      $014 TRACE; $016 is free). Decide the priority of trace and
      interrupt against TG68K (`setinterrupt` in its kernel takes
      either at the same boundary), and test STOP with it.
    - A dispatch that a redirect throws away must leave nothing behind:
      trace needed `tr_run` for that. A pending interrupt simply stays
      pending.
    - Every instruction that writes SR must end through `SRFIN` (T0 =
      the next PC), not with `end`: the next dispatch has to see the new
      S and T. An exception entry sets T1 (the frame's PC), T3 (the
      address, format $2), the vector with `misc=VECK k=` (+ $100 for
      format $2) and jumps to `EXC`. `EXC` and `SRFIN` use T0 and T2.
    - `IPC - 2` is the instruction's address only until a micro-op takes
      words with `q=`: take T3 first (TRAPcc does). DIVx.L and CHK2 will
      need that.
    - The zero divide is in place for DIVx.W (`DIVW` in `ucode.u`): the
      divider goes where `DIVW2` now jumps to `ILL`. Scc on memory goes
      into `SCC`'s other slots and `TCC`'s slots 0 and 1 (Scc abs.w and
      abs.l share TRAPcc's IR[5:3]).
    - The two read ports share one bank 1 register field (`rt`), the
      write port has its own (`rtw`).
    - `cc_cmp.py` now fails a run that stops early, and `STRICT=1`
      (set by `run.sh sup`) leaves nothing outside the comparison. Keep
      a marker after a tested instruction free of flags (gen_sup.py's
      `MARK`).
    - Timing: the dispatch path is the longest now (20.96 ns of 23.5).
      Anything added to the choice of how many words a dispatch takes
      (`n_take`) lands on it.
    - For the adapter (B1): `sup` rises inside `EXC` before the frame is
      written, and falls after RTE's reads; CACR's bits 3 and 2 stay set
      until the next MOVEC (TG68K clears them a step later).

## Phase 4: the report (14 December 2026)

### For Glen (the short version)

- **What was built.** A second 68020 core, written from nothing as a
  microcoded machine with its control in block RAM. It exists only in
  simulation and in standalone place-and-route runs. Nothing in the
  shipping build changed, and v2.2 stays the release.
- **What it does today.** Most of the 68000 instruction set plus a few
  68020 parts, about half of what TG68K executes. On those, 4,709 generated
  test cases give the same results as TG68K, none differ. It runs bench
  c to the right checksums. It has no interrupts, no user mode and one
  exception, so it cannot boot an Amiga yet.
- **Size.** 4,200 to 4,700 LUT4 now, against TG68K's 9,560. With the
  whole instruction set: an estimated 5,000 to 5,600. The adapter also
  shrinks, from 1,805 to an estimated 1,300 to 1,600, because the
  predictors of steps 15, 27 and 31 are not needed. Together that
  returns about 4,200 to 5,100 LUT4: the design would go from 63% full
  to about 43% to 47%.
- **Speed.** bench c takes 4.33 fabric clocks an instruction against
  7.03: **1.6 times faster at the same clock**, with the caches and the
  SDRAM modelled at their real latencies. Chip RAM and the 7 MHz bus
  are the same for both cores. This is simulation of one benchmark, not
  a SysInfo number.
- **Timing.** The core closes at 12x in both forms it could be built
  in, and so does the cache hit path. 16x and 20x should behave as v2.2
  does. **22x is not shown**: the probe is at 1.64 to 1.73 times the
  budget there, and the highest that has run on your board is 1.674.
- **What it costs.** 11 to 17 more sessions, and 3 to 5 rounds on your
  board at the end. The first 7 to 9 sessions need no hardware.
- **What it is for.** Room. An FPU (3,000 to 5,000 LUT4 estimated) or
  an x86 core for the AT-Once idea would fit beside it, and neither
  fits beside TG68K. The speed is a bonus.
- **The risk.** TG68K has run Amiga software for 15 years. A new core
  will meet programs that depend on something no test of ours covers.
  The plan below keeps TG68K as the build's default until the new core
  has passed everything TG68K passes.
- **Licence.** The new core has no TG68K code in it, so a build with it
  would have no LGPL-3.0 part. Details and limits below.

### Extrapolation to the whole 68020

**Microcode.** 237 words are written. For the same routines
`ARCH.md` 8.1 counted about 215 (my reading of its table), so its list
runs about 10% low. The
whole set was counted at 473 there, and the exception and interrupt
part is the one I trust least: **520 to 600 words** written.
- The address space is the tighter limit. The 237 words occupy 492 of
  1,024 addresses, because the EA routines and the source-kind tables
  sit at fixed addresses with empty slots between. The rest of the set
  brings its own tables. Plan for **2,048 addresses** (one more
  sequencer bit), or teach the assembler to put loose words into the
  empty slots.
- The words are full: 72 bits of microcode and 36 of decode, with no
  spare field. Privilege, the trap causes, the bitfield and BCD controls
  and the divider need bits. Plan for 81 or 90 bits and a 54-bit decode
  word.
- Block RAM: 2,048 x 90 is 10, the decode ROM 3: **up to 13**, against
  6 now. 21 are free.

**Size.** What is missing in the datapath, from `ARCH.md` 8.2's blocks
times the 1.4 to 1.8 that phase 2 confirmed: the divider (120), the
BFFFO encoder and the rest of the bitfield logic (about 80 more than is
there), BCD correction (100), SR with two stack pointers, the interrupt
compare and exception priority (80), the full-format address modes'
second base and null bits (about 100), wider microcode decodes (50).
About 530 on paper, 750 to 950 as built: **5,000 to 5,600 LUT4, 52% to
59% of TG68K**. Not the 40% the first estimate hoped for. With the
adapter: 6,300 to 7,200 against 11,365.

**Clocks per instruction.** bench c's mix is inside the subset, so the
whole set does not change its number: **4.3 to 4.4 clocks at 12x**,
0.62 of TG68K's. What can move it:
- down: fetching a Bcc's target when the Bcc is dispatched (phase 3's
  estimate: 10% of bench c), so about 3.9;
- up: the cache hit needing four clocks in the full design (4.9 for
  data, 5.3 for both). Both are still under TG68K's 7.03.
- Outside bench c the core is not always ahead. MULx.L is 12 clocks
  against 8. The divider is not written: a radix-2 one is about 70
  clocks for 32 bits, and TG68K's radix-8 one (step 38) is faster. The
  shifts and MOVEM are level. Bitfields, CAS and the memory-indirect
  modes are unknown. Interrupt entry and exceptions cost what the frame
  needs in writes, as on TG68K.
- The same speed multipliers are assumed. If the core could not run at
  22x where TG68K does, 20x at 0.62 of the clocks is still 1.47 times
  v2.2 at 22x on this benchmark.

### What is missing

| part | state | notes |
| --- | --- | --- |
| Exceptions: frames $0 and $2, the vector fetch through VBR, the causes (illegal, privilege, line A and F, TRAP, TRAPV, TRAPcc, CHK, divide by zero, trace, format error) | illegal instruction only, VBR taken as 0 | The frame builder is one shared routine. |
| Bus error (TG68K's own frame, `ARCH.md` 2.2) | not started | Needs `f_berr` and `d_berr` from the adapter, and a decision: match TG68K's frame or the 68020's $B. The Amiga hardly uses it; DiagROM and memory sizing do. |
| Interrupts: IPL compare, level 7, autovector, the acknowledge, STOP | `ipl` port unused | The sample point (between instructions) exists in the sequencer's dispatch. |
| User and supervisor mode: USP and one supervisor stack as TG68K, the S bit choosing A7, privilege check, MOVE USP | one stack; the privilege bit is in the decode word, unused | A7's choice is in the register-number path, which is on the core's longest path: a timing risk. |
| MOVEC | CACR only | VBR, SFC, DFC, USP, and what TG68K answers for MSP, ISP and CAAR. |
| The SR instructions: ORI, ANDI, EORI to CCR and SR, MOVE to SR, RTE formats $0 and $2, RTR, RESET | MOVE to CCR, MOVE from SR, RTE format $0 | |
| 68000 instructions not in the subset: BTST, BCHG, BCLR, BSET, NEG, NEGX, NOT, TAS, EXG, CMPM, ADDX and SUBX on memory, LINK, UNLK, RTR, CHK, MOVEP, MULx.W, DIVx.W, ABCD, SBCD, NBCD, TRAP, TRAPV, STOP | not written (some of the datapath is there: the bit test, the BCD carries, MULx.W's operands) | About 110 words by `ARCH.md`'s count. |
| 68020 instructions: bitfields (8), CAS, CAS2, CHK2, CMP2, PACK, UNPK, DIVx.L (32 and 64 bit), MULx.L from memory, EXTB (done), LINK.L, RTD, TRAPcc, Bcc.L (done), BKPT | MULx.L from Dn and #imm, EXTB | About 150 words. The divider is the largest new block. |
| 68020 addressing modes: the full-format extension word in all its forms, memory indirect pre- and post-indexed, on (An) and (PC) | `(bd.l,An,Xn)` and `(bd.l,Xn)` as a source | Each is an EA routine of 2 to 4 micro-ops and an extra read. |
| Small things the log lists | | A7 stays even on a byte push or pop; V on the 32-bit MULx.L; MOVEM with its own address register in the list. |
| The adapter | on paper (`ADAPTER.md`) | |
| The reference | TG68K's results on `gen_isa.py`'s cases | TG68K is not the 68020 everywhere (its bus error frame, undefined flags, one supervisor stack). Where they differ the choice is TG68K's behaviour, because that is what has run on Amigas. |

### The work left, in sessions

A session is one model session of the size of this study's phases. Each
stage ends with a test that passes or fails, and a stop point.

**Stage A: the whole instruction set, in the study bench. No hardware,
nothing in `rtl/` changes.**

| # | session | ends with |
| --- | --- | --- |
| A1 (**done**, 14 December 2026: the log) | The microcode format for the whole set: 2,048 addresses, the wider words, the assembler's packing. Privilege, two stacks, the exception frame builder, every cause but bus error, RTE, the SR instructions, MOVEC, TRAP and TRAPcc. | The ISA suite's exception and supervisor forms equal to TG68K's. Timing and size re-measured (the A7 choice). |
| A2 | Interrupts and STOP; the rest of the 68000 set (bits, NEG to TAS, LINK, MOVEP, BCD, MULx.W, the divider with DIVx.W). | Those forms equal. An interrupt test in `tb_cc.sv`. |
| A3 | The 68020 modes: full-format words, memory indirect, PC forms. | Every form of the suite that failed only for its mode now equal. |
| A4 | Bitfields, CAS, CAS2, CHK2, CMP2, PACK, UNPK, DIVx.L, MULx.L from memory. | The whole of `gen_isa.py` (the 1,800 cases of `isa_ref.hex` and more seeds): 0 differ, 0 outside the set. |
| A5 | A second reference: a 68020 test set that does not come from TG68K (WinUAE's cputest is the usual one; ask the user before downloading). Fix or list what differs. Size, timing, bench c and bench op again. | **Stop point 1.** Go on only if the core is under 5,700 LUT4, closes at 12x on every seed, and bench c is still under 5 clocks an instruction. |

**Stage B: the adapter and the system benches.**

| # | session | ends with |
| --- | --- | --- |
| B1 | The adapter as RTL (`ADAPTER.md`), in `study/` first, on a copy of `tb_tg68_bus.sv` with the assertions carried over, bus error included. | `bus` passes with the soft core. Mutants for the new rules (repeat on write, the redirect during a miss, `f_need`). |
| B2 | The top level with a build-time choice of core (TG68K stays the default). `top`, `fastmem`, `bench sd`, every bench. | **Stop point 2.** All three regression benches pass with either core. bench c, copy, read, scatter and chip measured against TG68K with the real SDRAM model, replacing section 5's model numbers. |

**Stage C: a build for Glen.**

| # | session | ends with |
| --- | --- | --- |
| C1 | `build.py` and `check_timing.py` for the new core (its 2T class and the 1T phase class, with the bench assertions that prove them). Timing closed at 12x by structure. Scored at 16x, 20x and 22x. | A test bitstream that passes `check_timing.py` at 12x, with the SDRAM pin rows. TG68K's v2.2 stays beside it. |
| C2 to C4 | Hardware rounds. Each is one report from Glen and one session on what it shows. First DiagROM, then Kickstart 1.3 to 3.2, Workbench, SysInfo, AIBB, xSysInfo, the SD card, then hours of Frontier at each speed. | **Stop point 3.** Runs what v2.2 runs, at 12x to 20x at least. |
| C5 | Release work: README, HISTORY, the licence text. | A release candidate. |

**Total: 5 sessions for stage A, 2 to 4 for B (each may take two), 4 to
8 for C: 11 to 17.** Stage A is the cheap part and the informative one:
after it the size, the timing and the instruction set are facts. The
weeks are in stage C, and they are Glen's time as much as a model's.

### The licence

Not legal advice, and the project's licensing is unresolved anyway
(`CLAUDE.md`).

- TG68K.C is LGPL-3.0, and the SD controller files are GPL-2.0-only.
  Those two may not be compatible in one bitstream. A build without
  TG68K has no LGPL-3.0 part, so that question goes away.
- The new core's text is new: a microcoded machine with a different
  structure, written from the Motorola manuals' definition of the
  instruction set. It contains no TG68K code.
- It was not written in a clean room. Phase 1 read TG68K's kernel and
  ALU to list what the core must do, and the tests compare with
  TG68K's results. Behaviour and test results are not the code, but if
  the licence matters to someone, say this plainly. Session A5's second
  reference would make the test side independent too.
- The files that hold TG68K's results (`sim/isa_ref.hex`) and the
  benches written around its ports stay in the repository as test
  material. They are not in a bitstream.
- The new core needs a licence of its own, chosen by Glen and the
  user. If the SD controller stays, it has to be one that can be
  combined with GPL-2.0-only code.
- Still open as before: `base64_gateware` has no top-level licence
  (jbilander), and Glen's own additions have none yet.

### The AT-Once angle

`study-atonce.md` says an x86 core would fit only beside a 68020 core
of about 40% of TG68K's size. The whole core is estimated at 52% to 59%,
so that sentence is not met as written. The room is close to what it
assumed all the same, because the adapter shrinks too:

| | logic cells |
| --- | --- |
| v2.2 today | 15,452 of 24,288 |
| what routes in practice | about 18,000 |
| after the swap (4,200 to 5,100 LUT4 back) | about 10,400 to 11,300 |
| room under the practical limit | **about 6,700 to 7,600** |

That is the budget for the x86 core, its bus controller (the XC2018's
logic, small) and its share of the SDRAM port. Whether a 286-class core
fits in it is the AT-Once study's phase C to measure; an FPU (3,000 to
5,000) and an x86 core together would not. One more thing follows from
this study for that one: an x86 core on this FPGA should be planned as
a two-clock or microcoded design from the start. A 16-register,
one-adder datapath did not make one clock at 85 MHz here.

### Recommendation

**Go on, in stages, with room as the goal and speed as the bonus. Start
with stage A and decide again at stop point 1.**

- The study's two questions have answers. Much smaller: yes, about half
  with the adapter counted (not the 37% to 47% of phase 1). Slower:
  no, 1.6 times faster on bench c at the same clock, and the adapter's
  real latencies did not take that away.
- The three things that could have ended it have been measured and
  none did: the micro-op's timing (two clocks, 3 to 5 ns to spare), the
  clock-enable form (4 to 5 ns to spare), the cache hit inside the
  micro-op (1.4 to 2.4 ns to spare; the thinnest of the three).
- What is not known: 22x; the size and timing of the second half of the
  instruction set; Chip RAM-bound code; and real software. Stage A
  answers the second for 5 sessions and no hardware time.
- **If the only goal were speed, I would not do it.** v2.2 is released
  and Glen calls the project essentially complete; 1.6 times on
  register and cache-bound code is real, but it is bought with 11 to 17
  sessions and a core nobody has run on an Amiga. The case is the room:
  an FPU or the AT-Once's 286 cannot be built beside TG68K at all.
- Keep v2.2 with TG68K as the release until stop point 3, and keep
  TG68K buildable after it.

