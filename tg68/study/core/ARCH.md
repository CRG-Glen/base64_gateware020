# A compact microcoded 68020 core: architecture on paper (study, phase 1)

14 December 2026. Phase 1 of `plans/study-compact-core.md`. Nothing here is
built or synthesized: every size and every clock count is an estimate, and
each one says whether it is counted from a structure or guessed. Phase 2
replaces the size and timing estimates with measurements, phase 3 the
clock counts.

Sources: the TG68K.C sources in `rtl/tg68/` and the adapter
`rtl/base64_tg68/tg68_bus.v`; `sh sim/run.sh bench op` and
`VLFLAGS=-DOPHIST sh sim/run.sh bench c` run on `main` (v2.2) today; the
MC68020 User's Manual (section 8 instruction timing, table 6-5 stack
frames, 4.3.1 CACR) and the M68000 Family Programmer's Reference Manual
(flags, opcode map), read from outside the repo.

## 1. Summary

| | TG68K.C (v2.2, measured) | compact core (estimated) |
| --- | --- | --- |
| LUT4 | 9,560 | **3,500 to 4,500** (blocks add up to about 2,500; see section 8) |
| LUT RAM (DPR16X4) | 24 | 32 |
| DSP | 10 | 4 |
| EBR | 0 | **6** (4 microcode, 2 decode); 21 are free |
| bench c, clocks per instruction | 7.03 | **2.1 to 3.6** (models A to C, section 7) |
| bench c, micro-ops per instruction | 1.70 steps | 1.33 micro-ops |

**Stop test (phase 1): passed.** The limit is 30% slower than TG68K at the
same clock, 9.14 clocks per instruction on bench c. The most cautious
model gives 3.60. The estimate would have to be wrong by a factor of 2.5
to fail it.

The reason is not that microcode is fast. It is that TG68K pays 4 clocks
for every step, and bench c is almost exactly 4 clocks times its steps
(51,888 clocks for 12,531 steps: 4.14 a step). A core that does one
register-to-register operation per clock has four times TG68K's step rate,
and it needs fewer than four micro-ops where TG68K needs one step.

**All of that depends on one thing this phase cannot show:** a micro-op
(register file read, operand select, 32-bit add, result select, register
file write) that fits one fabric clock. My count of that path is 10 to 11
ns against 11.75 ns at 12x (section 3.7). That is marginal, and it is the
number phase 2 exists to measure. If the micro-op needs two clocks, the
core is still faster than TG68K on paper (5.2 clocks an instruction in
model B, against 7.03), but the margin is small enough that the work may
not be worth it for speed alone.

> **Correction, 14 December 2026 (phase 2, measured):** the one-clock
> micro-op of section 3.7 does **not** close at 12x. Built and routed, it
> is 17.6 to 18.7 ns against 11.75 ns. The size estimate holds (about
> 3,600 to 4,250 LUT4). Section 12 has the measurements and what changes:
> the micro-op needs two clocks, so of section 7's models only **D** (5.2
> clocks an instruction) stands; A, B and C do not.

> **Phase 3, 14 December 2026 (measured):** the user chose the two-clock
> micro-op. Built, with real microcode for the 68000 integer subset, it
> runs bench c at **4.2 to 4.4 clocks an instruction** (TG68K 7.03), with
> results equal to TG68K's on 4,709 test cases, in 4,200 to 4,700 LUT4,
> and closes at 12x on four seeds. Section 13 has what was built; the
> plan's log has the numbers.

> **Stage A1, 14 December 2026:** the microcode format for the whole
> instruction set, privilege and the two stacks, the exception frames,
> trace, RTE, the SR instructions and MOVEC are built. Section 14 has the
> design and the list of places where the core follows TG68K and not the
> 68020.

## 2. What the core has to do (from the TG68K sources)

### 2.1 How TG68K runs today

- `tg68_bus.v` pulses `clkena` at most once in STEP = 4 clocks and reads
  the kernel's outputs SETTLE = 3 clocks later. Every register in the
  kernel and the ALU is gated by it, so the kernel is one 4T multicycle
  path (routed: about 39 ns kernel to kernel in v2.2).
- Each step does one thing on the bus, named by `busstate`: 00 fetch, 10
  read, 11 write, 01 nothing. A 32-bit access is one step when the kernel
  offers it on `long_cand` and the adapter answers `long_ack`. `skipfetch`
  marks a fetch whose word is not needed. `addr_early` (change 8) gives
  the adapter the next address a clock sooner.
- The adapter's sequencer is SETTLE, DECIDE, then a 4-clock step (internal,
  predicted fetch, predicted data read, posted write), a 5-clock one
  (cache hit through CCMP, FINISH), or a miss (SDRAM, or the 68000-style
  bus through the bridge).
- The kernel's control is a 60-state machine (`micro_states` in
  `TG68K_Pack.vhd`) plus an 89-bit `exec` vector decoded from the opcode in
  one large process. Its datapath is a 16 x 32 register file with three
  read ports (24 DPR16X4), one address adder, the PC adders, and the ALU
  (`TG68K_ALU.vhd`: add/sub, logic, BCD, bit operations, barrel shifter,
  bitfields, a DSP multiplier, a radix-8 divider).

### 2.2 The instruction set to match

The 68000 set, plus what TG68K does of the 68020: EXTB, long Bcc, LINK.L,
MULx.L and DIVx.L (32 and 64 bit), the bitfield group, CAS and CAS2, CHK2
and CMP2, PACK and UNPK, TRAPcc, RTD, MOVEC (SFC, DFC, CACR, USP, VBR,
CAAR; MSP and ISP are accepted and do nothing), the scaled index and the
full-format extension word with memory indirection. Not CALLM, RTM, MOVES,
BKPT or the coprocessor interface (F-line trap).

Things TG68K does that a program can see, which the new core must copy
because phase 3 compares against TG68K's results, not against the manual:

- The M bit of SR is always 0 (`FlagsSR(4) <= '0'`): one supervisor stack.
- Exception frames: format $0 (4 words) for interrupts, TRAP, illegal,
  A-line, F-line and privilege; format $2 (6 words, with the instruction
  address) for trace, TRAPV, TRAPcc, CHK, CHK2 and zero divide (`trap00`).
  That matches table 6-5 of the manual. A bus error pushes TG68K's own
  longer frame (`trap4` to `trap6`), not the manual's format $A or $B; RTE
  reads the format word and takes two more words for format $2.
- The flags the manual calls undefined (N and V of ABCD, SBCD, NBCD; N and
  V of CHK2; the flags of a divide that overflows) have TG68K's values in
  `sim/isa_ref.hex`. Either the microcode matches them or phase 3's
  comparison masks them. That is a decision for phase 3; masking is the
  honest choice where the manual says undefined.
- CACR: bits 3 to 0 leave the core on `cacr`; the adapter does the rest.

## 3. Datapath

```
          +----------------------- result bus (32) ---------------------+
          |                                                             |
     +----v-----+  A  +-------+     +------------------+   +--------+   |
     | register |---->| A mux |---->|  ALU: adder,     |-->| result |---+--> DOUT
     | file     |  B  +-------+     |  logic, misc     |   | mux    |
     | 32 x 32  |---->| B mux |---->|                  |   +---^----+
     +----^-----+     +---^---+     +------------------+       |
          |               |          shifter, multiplier, divider, BCD
          |   immediates, DIN, constants
          |          +----------+      +---------+
          +----------| AU: base |----->| AR      |--> data address
                     | + offset |      +---------+
                     +----------+----->  fetch redirect
   fetch unit: PC, fetch address, 3-word queue, IR  <-- instruction cache
```

### 3.1 Register file

32 entries of 32 bits in LUT RAM, two read ports (A and B), one write
port: 32 DPR16X4 (two copies of 2 banks x 8 cells). Bank 0 is D0-D7 and
A0-A7, with A7 the active stack pointer. Bank 1 holds the other stack
pointer, VBR, SFC, DFC, CAAR and four microcode temporaries. Changing S
swaps A7 with the shadow in two micro-ops.

Byte, word and long writes use three write enables ([7:0], [15:8],
[31:16]), so a byte write needs no merge with the old value.

TG68K's third read port (the index register, change 12) is not copied:
the index is read by a micro-op of its own.

Block RAM for the register file (two EBR, synchronous read) was
considered and rejected: the read would take a clock before every
micro-op, or need forwarding. LUT RAM reads in the micro-op that uses the
value.

### 3.2 ALU

- A mux: register port A, PC, AR, DIN, SR, 0.
- B mux: register port B, a 16-bit immediate sign-extended, a 32-bit
  immediate, the quick constant from IR (ADDQ's 1-8, MOVEQ's byte), DIN,
  1/2/4, with an invert for subtract.
- One 32-bit adder with carry in (X for ADDX, SUBX, NEGX and the BCD
  pair), one logic unit (AND, OR, EOR, pass).
- Result mux: adder, logic, shifter, multiplier and divider registers,
  the miscellaneous group (SWAP, EXT, EXTB, Scc's $00/$FF, bit set/clear,
  BCD-corrected sum).
- Flags: N, Z, V, C, X chosen by operand size. **Z and N are taken from
  the registered result in the following clock**, not from the adder's
  output: a 32-bit zero detect after the adder is the extra LUT depth the
  micro-op cannot afford. A Bcc straight after a compare still sees them,
  because its own first clock is after the compare's.

The ALU function and the flag rule come from the **decode ROM** (section
5), not from the microcode word, when the micro-op says "the
instruction's". One microcode routine then serves ADD, SUB, AND, OR, EOR
and CMP, another serves CLR, NEG, NEGX, NOT and TST.

### 3.3 Address unit (AU)

A second 32-bit adder: base (register port A, PC, AR, 0) plus offset (0,
plus or minus the operand size, a 16-bit or 32-bit displacement from the
queue, the brief word's d8, an index scaled by 1/2/4/8 and sign-extended
from a word, DIN). Its sum loads AR (the data address), redirects the
fetch unit, or is written to a register.

Separate from the ALU so that `(An)+`, `-(An)` and `d16(An)` operands cost
no micro-op of their own, and LEA is one. On this FPGA an adder is 17
CCU2C cells; what it costs is its input muxes (about 240 LUT4). Sharing
one adder would save those and add a micro-op to every memory operand,
which is where bench c's time goes (section 7).

An indexed address is two micro-ops (base + d8 into AR, then AR + the
scaled index). A three-input add in one micro-op would need a carry-save
row (32 LUT4) and a longer path. Not proposed.

### 3.4 Shifter: barrel in LUTs, or the DSP multiplier

| | LUT barrel | multiply by 2^n in the DSPs |
| --- | --- | --- |
| structure | 5 mux stages, bit reversal in and out for the direction, a fill mask, size placement, the V detect for ASL | a one-hot decode of the count, the 32 x 32 multiplier (shared with MULx), the product's two halves: low = left shift, high = right shift, their OR = rotate |
| LUT4 | about 400 (guess from the structure: 160 for the stages, 64 reversal, 100 masks, 60 size, 40 flags) | about 150 (decode 32, masks and select 120) |
| clocks for a register shift | 2 (register the operand and the count, then the result) | 3 (the DSP's input and output registers) |
| risk | 5 mux levels plus masks is about 8 ns: a clock of its own | ROXL/ROXR through X needs a 33-bit rotate: extra micro-ops |

**Proposal: the LUT barrel**, 2 clocks. bench c has 163 register shifts in
7,382 instructions, so the DSP variant costs 0.02 clocks an instruction
and saves about 250 LUT4. Phase 2 can build both; if the size is tight,
the DSP shifter is the first thing to trade.

### 3.5 Multiplier and divider

- **Multiply:** four MULT18X18D as a 32 x 32 unsigned multiplier with
  registered inputs and outputs (TG68K uses 10 DSPs). MULx.W is one DSP's
  worth of it, 2 clocks; MULx.L 4 to 5. Signed results by correction in
  microcode (subtract the other operand from the high half when an
  operand is negative).
- **Divide:** a restoring radix-2 loop, one bit a clock, on the ALU adder
  with a 64-bit remainder/quotient shift register. A micro-op with a loop
  count repeats itself, so the loop is not 16 or 32 microcode words.
  DIVU.W about 20 clocks, DIVU.L about 37, signed 3 more for the sign
  fixes. TG68K's radix-8 divider takes 36 and 64 clocks (9 and 16 steps),
  so radix 2 at one clock a bit is already faster.

### 3.6 Fetch unit

The PC, a fetch address with its own incrementer, a three-word queue and
IR. It reads the instruction cache ahead of the core, a pair of words a
clock when the cache has them, and stops when the queue is full. The
micro-op takes its extension words (one or two) from the queue's head.
A branch or jump loads the fetch address from the AU and empties the
queue.

This replaces three things in today's design: the kernel's fetch steps,
the adapter's fetch predictor (step 15), and the early fetch (step 31).
It is the largest change on the adapter's side (section 9).

### 3.7 The one-clock micro-op: the path that decides everything

Counted on the structure, LFE5U -6, with about 1 ns a LUT level routed
(the adapter's 1T paths in v2.2 are 4 to 5 levels and 10.8 ns):

| stage | ns (estimate) |
| --- | --- |
| microcode word out of the EBR's output register | 0.8 |
| register number select (IR field or constant) | 1.1 |
| LUT RAM read, bank select | 2.0 |
| B mux and invert | 1.2 |
| 32-bit carry chain | 2.8 |
| result mux | 1.5 |
| register file write setup, routing margin | 1.0 |
| **total** | **10.4** |

Budget at 12x: 11.75 ns. So it closes with about 1 ns to spare on paper,
which in this project means "may fail on seeds". Fallbacks, in order:
register the register numbers at dispatch (takes 1.1 ns out); make the
operand read a clock of its own for the instructions that can afford it;
accept a 2T micro-op (section 7, model D).

At 22x the same path has 6.4 ns in the timing model. It cannot pass
there, and neither do today's adapter paths (10.8 ns, 1.6 to 1.7 times
the budget, and they run on Glen's board). The honest target is **the
micro-op no slower than the adapter's existing 1T paths**: then the build
that runs at 22x today has no new reason not to. The kernel's 4T paths
are at 1.52x at 22x, so there is no margin to borrow from that side
either.

## 4. Microcode

### 4.1 The word

Horizontal: each field drives a mux select or an enable through at most
one small decode. 63 bits used, stored 72 wide.

| field | bits | meaning |
| --- | --- | --- |
| `ra`, `rb` | 3 + 3 | what addresses read ports A and B: IR[2:0] as the EA register, IR[11:9] as Dn or An, the extension word's register, A7, a temporary |
| `rt` | 3 | which temporary or special register (bank 1) |
| `rw`, `rws`, `wsz` | 3 + 1 + 2 | write: which register, from the result bus or the AU, size (byte, word, long, the instruction's) |
| `asel`, `bsel` | 3 + 3 | A and B muxes |
| `fn` | 4 | ALU function, or "the instruction's" (from the decode ROM) |
| `cc` | 3 | flags: none, logic, arithmetic, with X, Z only, the instruction's |
| `aub`, `auo`, `aud` | 2 + 3 + 2 | AU base, offset, destination |
| `mem`, `msz` | 3 + 2 | none, read, write, read for modify, interrupt acknowledge; size |
| `q` | 2 | extension words taken from the queue |
| `seq` | 3 | next, jump, call, return, end (dispatch the next instruction), EA dispatch, jump on condition, repeat |
| `cond` | 4 | the condition for `seq` |
| `next` | 10 | address |
| `misc` | 4 | load SR, set S, load the loop counter, raise a trap |

1,024 words x 72 bits = **4 EBR** (1,024 x 18 each). 54 bits (3 EBR) is
possible with more encoding; not worth a decode level.

### 4.2 The sequencer

- The microcode ROM's own registers are the pipeline: its address
  register is the micro-PC, its **output register** is the microinstruction
  register. Without the output register the word arrives 5 ns into the
  clock and the micro-op cannot close.
- So a word chosen in clock t runs in clock t + 2, and the word after a
  jump always runs (a delay slot, as on an early RISC). The microcode
  assembler fills it with the routine's last useful micro-op. A routine's
  **last but one** micro-op carries "end", so the next instruction's first
  micro-op follows the last one with no gap.
- A one-micro-op instruction has nowhere to put "end". The decode ROM
  marks these (`single`), and the sequencer dispatches the instruction
  after it one clock later by itself. That gives one clock an instruction
  for runs of register operations, which is where 1.00-step instructions
  (47% of bench c) get their 4x.
- A return stack of two entries for the EA routines and the exception
  frame builder.
- Conditions (16): the instruction's condition code on the registered
  flags, zero and sign of the result register, the loop counter at zero,
  the MOVEM mask empty, supervisor, trace, an interrupt pending, the
  extension word's bits for full-format addressing (base suppress, index
  suppress, the displacement sizes, the indirection type).
- "Repeat": the micro-op runs again until the loop counter is zero. Used
  by the divider and MOVEM.
- A stall input holds everything (the EBRs' clock enables and the
  registers' enables) while a memory access is not done or the queue has
  not got the words the micro-op takes. It is driven from a register, so
  it is not a new 1T path from the cache's tag compare.

## 5. Decode: opcode to microcode through block RAM

A **decode ROM** of 1,024 entries, addressed by `opcode[15:6]`, 36 bits
wide: **2 EBR**. One entry:

| field | bits | meaning |
| --- | --- | --- |
| `entry` | 10 | the execute routine |
| `ea` | 3 | what to do with the EA in IR[5:0]: nothing, compute the address, read the operand, read for modify; or "dispatch on IR[5:3]" for the groups below |
| `fn`, `cc` | 4 + 3 | the instruction's ALU function and flag rule |
| `size` | 2 | byte, word, long, or IR[7:6] |
| `modes` | 4 | which of 16 allowed-EA sets applies (data, memory, control, alterable, ...): the illegal-instruction check |
| `priv`, `single`, `len` | 1 + 1 + 2 | privileged; one micro-op; words the instruction takes, where the opcode alone decides it |

The low six bits are handled in LUTs, about 25 of them:

- The EA mode becomes a 4-bit code (modes 0 to 6, then 7.0 to 7.4: 12
  values). With `ea` set, the first microcode address is the **EA
  routine** for that code and the execute routine goes on the return
  stack. No clock is spent choosing: the load's first micro-op is the
  address.
- The mode code is checked against the `modes` set; a miss dispatches
  the illegal-instruction exception.
- `opcode[15:6]` is not enough where the low bits pick the instruction,
  not an operand: line 4's $4E40-$4E7F (TRAP, LINK, UNLK, MOVE USP, then
  RESET to RTR and MOVEC by IR[2:0]); MOVEP, DBcc and TRAPcc (mode 001 or
  111 where an EA is not allowed); ABCD, SBCD, ADDX, SUBX, EXG, PACK,
  UNPK and CMPM (modes 000 and 001 of an ALU line); the register shifts
  (IR[5:3] is the kind and the count's source). For these `ea` says
  "dispatch on IR[5:3]": the mode bits are ORed into `entry`'s low bits,
  eight entry points. $4E70-$4E77 and MOVEC take one more microcode jump
  on IR[2:0].
- MOVE's destination (IR[11:6]) is a second dispatch that the execute
  routine asks for with `seq`: the same 4-bit code from the destination
  mode, into the store routines.
- The second word of an instruction that has one (bitfields, MULx.L and
  DIVx.L, CAS, CHK2, MOVEC, MOVEM's mask) is read by microcode from the
  queue. Its register fields reach the register file through `ra`/`rb`'s
  "extension word" setting.

The size mostly comes straight from IR[7:6]. `size` in the ROM covers
the lines where it does not (MOVE's own encoding, the address-register
forms, the fixed sizes).

## 6. Effective addresses

One routine per mode, shared by every instruction. Each ends with the
address in AR, and the operand in DIN if the decode ROM asked for a
read. The micro-ops:

| mode | micro-ops | notes |
| --- | --- | --- |
| Dn, An | 0 | the execute routine reads the register itself |
| (An) | 1 | AR = An |
| (An)+ | 1 | AR = An; An = An + size, written from the AU (byte on A7: 2) |
| -(An) | 1 | AR = An - size; An = the same |
| d16(An), d16(PC) | 1 | AR = base + the queue's word |
| d8(An,Xn), d8(PC,Xn) | 2 | AR = base + d8; AR = AR + Xn scaled |
| abs.W, abs.L | 1 | AR = the queue's word or pair |
| #imm | 0 | the B mux takes it from the queue |
| full format, no indirection | 2 to 4 | base or 0, + bd (word or long), + index |
| full format, memory indirect | 4 to 7 | the same, a read, then + od and, post-indexed, + index |

For a read, the cache is looked up in the clock after the address
micro-op and the data is in DIN at its end: **address, wait, use** is 3
clocks for a load into a register. The wait clock belongs to the routine
(a micro-op that does nothing, or one that does something useful, such
as MOVE's destination address).

A real 68020 from its cache takes 6 clocks for `move.l (a0),d1` and 9 for
the indexed form (manual, table 8.2.6, cache case), with a 3-clock bus
cycle in each. The 3 and 4 here are the same micro-op counts with a
1-clock cache instead. That is the sanity check on the counts: they are
neither better than the 68020's own microcode nor far from it.

## 7. Micro-ops and clocks per instruction

### 7.1 Clock model

- **A, as designed:** one clock a micro-op; a read is address, wait, use
  (3 clocks); a store is 2 (the micro-op, and a clock before the next
  access because a cache write and a read of the same row cannot share an
  edge); a taken branch, jump or return refills in 3 clocks (cache read,
  decode ROM, microcode ROM) after the micro-op that knows the target;
  register shifts 2.
- **B, cautious:** one more clock on every read (the tag compare
  registered before the data is used), every store and every refill;
  shifts 3.
- **C, pessimistic:** B plus one lost clock on every instruction, as if
  the dispatch overlap of section 4.2 did not work at all.
- **D:** B with a micro-op that needs two fabric clocks: twice B.

`study/core/uop_model.py` holds the per-instruction numbers and does the
sums. They are my counts from the routines above, not measurements.

### 7.2 bench op's list

TG68K: measured today (`sh sim/run.sh bench op`). 68020: the manual's
cache case, for scale.

| instruction | TG68K clocks | 68020 | micro-ops | A | B |
| --- | --- | --- | --- | --- | --- |
| nop, move.l d6,d1, moveq, add.l, addq.l, cmp.l, ext.l, st | 4.00 | 2 to 4 | 1 | 1 | 1 |
| tst.l d1 / swap d1 | 4.69 / 5.75 | 2 / 4 | 1 | 1 | 1 |
| btst #3,d1 | 8.00 | 4 | 1 | 1 | 2 |
| lsl, lsr, asr, rol by a constant; lsl.l d3,d1 | 4.00 | 4 to 8 | 2 | 2 | 3 |
| bfextu d6{4:8},d1 | 12.00 | 8 | 4 | 4 | 6 |
| mulu.w, muls.w | 4.00 | 27 | 2 | 2 | 3 |
| mulu.l / muls.l | 8.00 | 43 | 4 / 5 | 4 / 5 | 5 / 6 |
| divu.w / divs.w | 36.00 | 44 / 56 | 20 / 23 | 20 / 23 | 22 / 25 |
| divu.l / divs.l | 64.00 | 78 / 90 | 37 / 40 | 37 / 40 | 39 / 42 |
| move.l (a0),d1, move.w (a0),d1, add.l (a0),d1 | 9.00 | 6 | 2 | 3 | 4 |
| move.l 4(a0),d1 | 13.00 | 7 | 2 | 3 | 4 |
| move.l (a0,d3.w*4),d1 | 13.00 | 9 | 3 | 4 | 5 |
| move.l $08020100,d1 | 14.00 | 6 | 2 | 3 | 4 |
| move.l #imm32,d1 | 9.00 | 6 | 1 | 1 | 1 |
| move.l d1,(a0), move.w d1,(a0) | 8.44, 8.31 | 4 | 1 | 2 | 3 |
| clr.l (a0) | 17.12 | 6 | 1 | 2 | 3 |
| move.l (a0),4(a0) | 17.00 | 9 | 2 | 4 | 6 |
| addq.l #1,(a0) | 17.00 | 8 | 2 | 4 | 6 |
| lea 4(a0),a1 | 8.00 | 4 | 1 | 1 | 1 |
| push + pop long | 17.88 | 11 | 3 | 5 | 7 |
| link + unlk | 25.00 | 11 | 6 | 7 | 9 |
| movem.l 15 registers out + in | 170.69 | 127 | 34 | 65 | 95 |
| bra.s; bne.s taken | 8.00 | 6 | 1 | 4 | 5 |
| beq.s not taken | 8.00 | 4 | 1 | 1 | 1 |
| bsr.s + rts + bra.s | 33.00 | 23 | 6 | 14 | 19 |
| jsr (a2) + rts | 25.00 | 17 | 5 | 10 | 14 |
| dbra taken | 12.00 | 6 | 2 | 4 | 5 |

Where the compact core does **not** win: multiplies and shifts are about
level (TG68K does them in one 4-clock step), and MOVEM's stores are
limited by how fast fast RAM takes posted writes, which this study has
not measured (model A assumes one every 2 clocks, B every 3).

### 7.3 bench c's mix

`VLFLAGS=-DOPHIST sh sim/run.sh bench c`, v2.2, today: **7,382
instructions, 12,531 steps (1.70 each), 51,888 clocks (7.03 each)**. (The
plan's 1.80 was measured before step 38.) The largest kinds, with the
model's clocks:

| kind | count | TG68K clocks each | micro-ops | A | B |
| --- | --- | --- | --- | --- | --- |
| bcc (67% taken) | 1,133 | 8.0 | 1 | 3.0 | 3.7 |
| move.b mem to reg | 824 | 9.0 | 2 | 3 | 4 |
| addq reg | 839 | 4.1 | 1 | 1 | 1 |
| move.l reg to mem | 360 | 8.9 | 1 | 2 | 3 |
| move.b reg to mem | 300 | 8.2 | 1 | 2 | 3 |
| add, cmp reg to Dn | 1,100 | 4.0 | 1 | 1 | 1 |
| move.l mem to reg | 228 | 9.7 | 2 | 3 | 4 |
| move.l mem to mem | 132 | 15.7 | 2 | 4 | 6 |
| jsr | 109 | 16.1 | 2 | 4 | 6 |
| rts | 109 | 13.5 | 3 | 6 | 8 |
| movea.l mem | 132 | 11.2 | 2 | 3 | 4 |
| moveq | 348 | 4.0 | 1 | 1 | 1 |
| addq mem (a long mode: 7 TG68K steps) | 36 | 30.6 | 4 | 6 | 8 |
| shift reg | 163 | 4.0 | 2 | 2 | 3 |
| the other 31 kinds | 1,569 | 6.2 | | | |

Totals (`python3 sim/ophist.py < c.log | python3 study/core/uop_model.py`):

| | clocks | per instruction | against TG68K |
| --- | --- | --- | --- |
| TG68K, measured | 51,888 | 7.03 | 1.00 |
| micro-ops | 9,793 | 1.33 | |
| model A | 15,221 | 2.06 | 0.29 (3.4 times faster) |
| model B | 19,188 | 2.60 | 0.37 (2.7 times) |
| model C | 26,570 | 3.60 | 0.51 (1.95 times) |
| model D (2T micro-op) | 38,376 | 5.20 | 0.74 (1.35 times) |
| stop-test limit | | 9.14 | 1.30 |

### 7.4 What these numbers do not say

- bench c runs from fast RAM with the caches on and hits nearly every
  time. Code that waits for Chip RAM, the ROM over the 7 MHz bus, or
  SDRAM misses waits exactly as long with any core. SysInfo and AIBB will
  move less than bench c; Frontier, which Glen's runs show is partly
  bound by something else, less again.
- The comparison is at the same clock. If the micro-op closes at 12x but
  the build then cannot run at 20x or 22x as v2.2 does, compare in time:
  TG68K at 22x is 7.03 x 6.41 ns = 45 ns an instruction; model B at 12x is
  2.60 x 11.75 = 31 ns. Still ahead, by 1.5 times instead of 2.7.
- A real 68020 at its cache case is about 5 to 6 clocks an instruction on
  this mix. A figure of 2 to 2.6 says this design is closer to a 68030
  with a one-clock cache than to a 68020. That is what a one-clock
  micro-op and a prefetch queue give; it is also why the one-clock
  micro-op is the thing to doubt.

## 8. Size

### 8.1 Microcode words

| group | words |
| --- | --- |
| reset, dispatch, shared ends | 8 |
| effective addresses (section 6), all modes, read and address-only | 60 |
| MOVE and MOVEA: the store routines by destination mode | 30 |
| ADD/SUB/AND/OR/EOR/CMP, to register and to memory, the A, I and Q forms, ADDX/SUBX, CMPM, Scc, DBcc | 30 |
| CLR, NEG, NEGX, NOT, TST, TAS, EXT, EXTB, SWAP, EXG | 16 |
| BTST, BCHG, BCLR, BSET | 8 |
| shifts and rotates, register and memory | 10 |
| Bcc, BRA, BSR (three sizes), JMP, JSR, RTS, RTR, RTD, LINK, UNLK, NOP | 37 |
| MOVEM (four routines) | 16 |
| MULx.W, MULx.L (32 and 64 bit) | 13 |
| DIVx.W, DIVx.L (32 and 64 bit), overflow, zero | 24 |
| MOVEP, CHK | 20 |
| ABCD, SBCD, NBCD, PACK, UNPK | 22 |
| bitfields: eight operations, register and memory | 45 |
| CAS, CAS2, CHK2/CMP2 | 44 |
| TRAP, TRAPV, TRAPcc | 7 |
| MOVE to and from SR, CCR, USP; the immediates to CCR and SR; MOVEC; RESET; STOP; RTE | 43 |
| exceptions: the frame builder (formats $0, $2, the bus error frame), interrupt acknowledge, vector fetch, each cause's entry | 40 |
| **sum** | **473** |
| with 15% for delay slots that cannot be filled | about 550 |

A count from a list of routines, not from written microcode: expect it
to grow. It has to nearly double to pass 1,024, so **4 EBR of microcode
and 2 of decode: 6 EBR**, of 21 free.

### 8.2 LUT4 by block

"Counted" means bits times LUTs a bit from the structure. "Guess" means
I have no structure detailed enough to count.

| block | LUT4 | basis |
| --- | --- | --- |
| register file: bank select on two ports, address and write-enable muxes (plus 32 DPR16X4) | 100 | counted |
| A mux (6 inputs) and B mux (8 inputs, invert) | 224 | counted: 3 and 4 LUT4 a bit |
| ALU adder (17 CCU2C) and logic unit | 66 | counted |
| result mux (7 inputs) | 96 | counted |
| flags by size, CCR update rules, the 16 conditions | 70 | guess |
| address unit: base mux, offset mux, index scale and extend (plus 17 CCU2C) | 240 | counted |
| DIN extend and DOUT | 66 | counted |
| fetch unit: queue and its shifting, PC and fetch address (31 CCU2C), redirect | 200 | guess |
| barrel shifter | 400 | guess from the structure (section 3.4) |
| multiplier's partial-product adders (4 DSP, about 50 CCU2C) | 40 | counted |
| divider: 64-bit shift register's muxes, control | 120 | guess |
| bitfield mask generator, BFFFO's priority encoder | 130 | guess |
| BCD correction; the bit-number decode and test | 100 | guess |
| MOVEM mask and priority encoder | 40 | counted |
| SR, interrupt compare, exception priority and vector number | 80 | guess |
| sequencer: next-address mux, return stack, conditions, EA dispatch codes, allowed-mode check, loop counter, stall | 220 | guess |
| microcode field decodes | 130 | guess |
| memory interface: request and stall, unaligned accesses in two parts, byte lanes | 200 | guess |
| **sum** | **2,522** | |

About 1,000 of the sum is counted and 1,500 guessed. A sum of blocks on
paper is always low: the muxes that join them, the enables and the
special cases are not in it. TG68K's own numbers show the scale of that:
its ALU has one adder, a shifter, a multiplier and a divider, and is
4,381 LUT4. So the estimate I would plan with is the sum times 1.4 to
1.8: **3,500 to 4,500 LUT4, 37% to 47% of TG68K's 9,560**, and about 800
FF. Phase 2's limit is 5,700 (60%). The estimate passes it, with less
margin than the speed estimate has.

What that buys: 5,000 to 6,000 LUT4 back, on top of today's 2 to 2.5k of
headroom. That is the room `study-fpu-compact.md` wanted for an FPU (3 to
5k).

Outside the core, the adapter loses its step logic, the fetch predictor
and the early fetch, and gains the fetch unit's cache port. I have not
estimated the net; it is not in the 9,560 either.

## 9. Emulation traps: little to gain

The plan allows rare instructions to trap to software if that saves
something real. In this architecture it does not, because a rare
instruction costs microcode words, and those are in block RAM that is
there anyway:

| candidates | microcode words | LUT4 that only they need |
| --- | --- | --- |
| CAS, CAS2, CHK2/CMP2 | 44 | none |
| MOVEP | 14 | none |
| PACK, UNPK | 10 | about 10 |
| 64-bit MULx.L and DIVx.L forms | about 12 | about 40 (the divider's upper half is there for the 32-bit remainder anyway) |
| bitfields | 45 | about 130 (mask generator, BFFFO) |
| **all of them** | **125 of about 550** | **about 180 of about 4,000** |

The 68060 traps CAS2, CHK2/CMP2, MOVEP and the 64-bit multiply and divide
(its unimplemented integer instruction exception), so there is a
precedent, and that list is the only one I would consider. A program
would see the right result 50 to 100 times slower, through the illegal
instruction vector, and the handler would have to be resident (in the
MapROM image or a module), which is new software to write, ship and
keep working with programs that take the vector themselves.

**Recommendation: no emulation traps.** They save under 5% of the core
and add a software deliverable. Keep the 68060's list in reserve for one
case only: the microcode not fitting 1,024 words.

## 10. The bus contract (an outline; phase 4 does this properly)

Today the kernel is stepped. The new core would run freely and be
stalled:

- **Fetch port:** the fetch unit gives a fetch address; the adapter
  answers with one or two words and a valid, or nothing yet. On a miss
  the adapter fills as today and the queue simply stays short.
- **Data port:** address, size, read or write, write data, a request for
  one clock; the adapter answers done, with read data. A cache hit
  answers in the next clock. Everything else (SDRAM, the bridge, Chip RAM
  through the write buffer) holds the core's stall as long as it needs.
- **Unchanged:** the caches' contents and coherency rules, the direct
  SDRAM port, the bridge, the slaves, CACR, the speed switch.
- **Gone:** STEP, SETTLE, `step()`, the three `clkena_lw` copies,
  `long_cand`/`long_ack`, `skipfetch`, `addr_early`, the fetch and data
  predictors. `check_timing.py`'s multicycle classes for the kernel go
  too: the whole design becomes ordinary single-clock logic, which
  nextpnr can check by itself.

That last point is a benefit and a cost. Today the 4T kernel hides a 39
ns path. A single-clock core has nowhere to hide one.

## 11. Open risks, largest first

1. **The one-clock micro-op at 12x** (section 3.7): 10.4 ns counted
   against 11.75. Phase 2 measures it. Everything in section 7 scales
   with it.
2. **The size multiplier** (section 8.2): 1.4 to 1.8 is a judgement. At
   2.3 the core passes phase 2's 5,700 limit no longer.
3. **The cache in one clock.** The models assume the data cache answers
   in the clock after the address. Today a predicted hit is 4 clocks and
   an unpredicted one 5, inside a step. The EBR and the tag compare are
   the same; what changes is that nothing waits for them. Model B's extra
   clock is the allowance.
4. **Compatibility is with TG68K, not with the manual**: its bus error
   frame, its undefined flags, its single supervisor stack. Phase 3's
   comparison finds these one by one; the count is unknown.
5. **The work.** About 550 microcode words, a microcode assembler, a new
   adapter contract and the full regression on a core nobody has run on
   an Amiga. TG68K has 15 years of Minimig and MiST users behind it.

## 12. Phase 2 corrections (14 December 2026, measured)

Built in `study/core/rtl/` with placeholder ROM contents; numbers and the
method are in the plan's log. What was wrong or different here:

**Timing (section 3.7): wrong by a factor of 1.7.** The estimate counted
about 10 LUT levels at 1 ns. The routed path has 14 to 16 levels at 1.2 ns
(routing is 80% of it; several hops are 2 ns):

| stage | estimated ns | measured ns (seed 4) |
| --- | --- | --- |
| microcode word out, to the register number mux | 0.8 | 1.7 |
| register number select (8 sources) | 1.1 | 3.0 |
| LUT RAM read, bank select, A/B mux | 3.2 | 5.9 |
| carry chain | 2.8 | 1.0 to 2.8 |
| result mux, write data mux, write | 2.5 | 6.5 |
| **total** | **10.4** | **18.0** |

The muxes are the error: an 8 to 12 input mux in LUT4s is two or three
levels with their routing, not one. And it is not one path. With the
register file's ports registered (timing probes `OPREG`, `DECREG`,
`SH_OUTREG`), these are each 15 to 18 ns on their own: the shifter to the
register file; the decode ROM's output to the microcode ROM's address
(the EBR's clock-to-output alone is over 5 ns); operand registers through
the B mux, adder and result mux to a register; the result register
through the zero detect and the condition to the microinstruction
register. So a three-stage pipeline with forwarding would not give one
dependent micro-op a clock at 85 MHz either.

**What ARCH.md needs: the two-clock micro-op** (the last fallback of
3.7, model D). The whole core is then a 2T multicycle block, enabled
every second clock: 18.7 ns worst against 23.5 ns at 12x, on every seed.
At 22x that is 1.46 times the budget, inside what today's build runs at
(1.64). bench c on paper: 5.2 clocks an instruction against TG68K's 7.03.

**Size (section 8.2):** the total is inside the planned range, but the
blocks are not where the table put them. ALU with its muxes 1,468 LUT4
(estimated about 490), barrel shifter 840 to 1,050 (400), address unit
414 (240); the sequencer, fetch unit, flags and memory interface came out
at or under their guesses.

**Built differently (the RTL is the reference now):**

- The microcode word uses all 72 bits (63 here): `rt` 4, `bsel` 4, `auo`
  4, a 3-bit `mf` for the miscellaneous group, `misc` 5, and `cred`
  (redirect only if the condition holds, which makes Bcc one micro-op).
  The decode word has `mf` too (33 of 36 bits).
- A mux 8 inputs (adds the divider's remainder and the result register),
  B mux 12, result mux 9, AU offset 10.
- Extension words: the two words after the opcode are copied into an
  `ext` register at dispatch (or by `q`), and the muxes read `ext`, not
  the queue's head. IR, the decode fields and `ext` go through a
  two-stage pipeline so the delay-slot micro-op still sees the old ones.
- A dispatch waits for a full queue (three words). The decode ROM reads
  the queue's next head on every edge. `f_addr` is combinational (the
  address unit on a redirect). A redirect costs 4 dead micro-op slots,
  which is model B's refill, not A's 3.
- The microinstruction register is 72 fabric flip-flops after the EBR
  (yosys does not use the EBR's output register).
- BCD correction is a micro-op of its own on the registered sum.
  ROXL/ROXR go one bit a micro-op. MULx.W is 3 micro-ops (load, product,
  write), not 2. The byte `(A7)+` adjustment is not built.

## 13. Phase 3: the two-clock micro-op as built (14 December 2026)

The RTL in `rtl/` and the microcode in `ucode/` are the reference; this
section says where they differ from sections 3 to 7 and 12.

**The clock.** `cc_core` makes `ce`, high every second clock (`UOP2T = 1`).
Every register in the core is enabled by it, so every path has two
clocks, and the fetch and data ports change and are sampled only at
clocks with `ce`. The same thing as a divided clock is `UOP2T = 0` on a
clock of half the rate: that is how `cc_wrap` is placed and routed.

**Ports** (section 10's outline, made concrete for the bench):

- Fetch: `f_addr` (a word address, combinational) is taken at a clock with
  `ce`; `f_data` and `f_valid` (0, 1 or 2 words) answer at a later one.
- Data: `d_req` with a byte address of any alignment, a size, and data
  left-aligned, until `d_done`. An access that crosses a word pair is
  the adapter's to split (phase 2 had that in the core). The request has
  its own address register, so AR can move on while a write is in flight.
- An answer within two clocks costs nothing more than one within one.

**Sequencer.** The pipeline is still address -> ROM output -> the
microinstruction register, so the word after a jump runs. New:

- The decode ROM's entry is a small table by the kind of source: Dn,
  An, #imm, memory (`entry`, `+2`, `+4`, `+6`). MOVE has one table for
  each destination mode, since the decode ROM's ten bits include it.
- At dispatch the sequencer sets a plan for the next three micro-op
  addresses (`n1` to `n3`): the EA routine, then the execute routine,
  then the next dispatch. So a one-word EA routine and a one-word
  execute routine need no sequencing micro-ops and no "end": `move.l
  (a0),d1` is two micro-ops and one wait. The decode ROM says which
  variants are one micro-op (`single`, `isingle`, `xsingle`).
- An instruction with an immediate before its EA (ADDI and the like) has
  one word that keeps the immediate and takes the EA's words, then the
  EA routine, then the execute micro-op. JSR has its push, then the EA
  routine of the kind that jumps.
- EA routines come in four kinds: address into AR, address and read,
  address into An (LEA is one micro-op), address into the PC (JMP is
  one micro-op and its refill).
- MOVE to a destination with extension words, from memory: the words go
  into `dx` in the micro-op after the dispatch and become `ext` when
  the EA routine is done.
- `xw` keeps the instruction's second word (MULx.L's registers, the
  full-format index).
- `seq` codes: next, jump, jump by IR[2:0], return, end, EA routine,
  jump on condition, repeat. No call stack: nothing needed one.

**Memory rule.** A micro-op that uses DIN or starts an access waits for
the access in flight; any other runs beside it. So a store is one
micro-op and the instruction after it runs during the write, a load's
wait can hold a useful micro-op (MOVE memory to `(An)+` updates An in
it), and two accesses in a row are two micro-ops apart.

**Micro-ops an instruction** (two clocks each; the plan's log has the
clocks measured):

| | micro-ops | waits |
| --- | --- | --- |
| register to register, MOVEQ, ADDQ, EXT, SWAP, Scc Dn | 1 | |
| load, ALU from memory: (An), (An)+, -(An), d16, abs | 2 | 1 |
| the same, indexed | 3 | 1 |
| store from a register (not indexed, not (An)+) | 1 | |
| ALU to memory, ADDQ to memory | 2 | 1, and 1 after it for the write |
| MOVE memory to memory | 2 | 1 |
| LEA; indexed | 1; 2 | |
| shift by a count; ROXx | 2; 4 + the count | |
| Bcc not taken; taken; BRA | 1; 1 + 3 empty | |
| BSR; JSR (An); RTS | 2 + 3; 2 + 3; 2 + 1 wait + 3 | |
| DBcc taken | 2 + 3 | |
| MOVEM | about 5 + 2 a register out, 3 in | |
| MULx.L | 6 | |

**Datapath changes.** B mux: the immediate by the instruction's size,
and a register sign-extended from a word (ADDA.W). The size constant and
the flags' size follow the memory operand. The shifter can shift its own
register by one (ROXx: a micro-op a bit, repeated by the loop counter).
The multiplier's high half is corrected for signed operands in logic,
not microcode. The address unit has the branch displacement (8, 16 or 32
bits by the opcode) and a second index input from `xw`.

**What section 7's model had wrong.** Micro-ops an instruction on bench
c: 1.68, not 1.33, because the model counted a redirect as clocks, not
as micro-ops, and MOVEM, JSR and the shifts cost more. Clocks: 4.24 at
latency 1, where model D said 5.20: the model charged a read two extra
micro-ops, and one is enough because the cache's answer fits inside the
wait.

**Still open** (the plan's log lists them): the adapter, interrupts and
the other exceptions, user mode, the rest of the instruction set, and
the enable path if the core is not given a divided clock.

**Phase 4** (14 December 2026): the adapter is designed in `ADAPTER.md`,
which also has the enable path measured (it closes) and the cache hit
path routed with the real RAMs. Two changes to the RTL came with it:
`run` is split into `go` and `run` (`cc_core.v`), and the data port has
`d_addr_n`.

## 14. Stage A1: the wider format, privilege and exceptions (14 December 2026)

The RTL and the microcode are the reference; the plan's log has the
numbers. This section says what was added to section 13 and why.

### 14.1 The format

| | phase 3 | stage A1 |
| --- | --- | --- |
| microcode ROM | 1,024 x 72 (4 block RAMs) | **2,048 x 90 (10)**, 88 bits used |
| decode ROM | 1,024 x 36 (2) | **1,024 x 54 (3)**, 39 bits used |
| microcode address | 10 bits | 11 |

New or wider microcode fields (`rtl/cc_defs.vh`, the same table in
`ucode/uasm.py`): `cond` 5 bits (23 conditions used), `next` 11, `misc`
6 (29 codes used), `k` 9 (a constant of its own: the vector number and
frame format, or a loop count; it was the `next` field, so a micro-op
could not set a vector and jump), `rtw` 4 (the bank 1 register of the
write port; the two read ports share `rt`, so `VBR + offset -> T0` is one
micro-op). Decode word: `entry` 11 bits, `ea` 4 (code 8 is new, below),
`modes` 5 (16 sets are used). Two bits of the microcode word and 15 of
the decode word are free for stages A2 to A4.

The assembler packs the fields and, new, the routines: a routine after
`.float` has no address of its own and goes into the first gap that
holds it, at or above $100 (below are the entry points and the EA
routines' slots). The tables and EA routines keep their fixed addresses.
Now 493 words are written (a routine that fills several table slots
counted once a slot), 692 of 2,048 addresses are used with the unused
table slots, and the last used address is $32C: more than half of the ROM
is empty. Synthesis keeps 11 block RAMs of the 13: columns that are 0 in
every word cost nothing.

### 14.2 A7 and the two stacks: which implementation, and why

**Chosen: A7's entry in the register file is always the stack pointer of
the mode the core is in. The other one is in bank 1 (`USP`, `SSP`), and
the microcode moves the two when S changes.** In supervisor mode `USP`
holds the user stack pointer (MOVE USP and MOVEC USP read and write it
there); in user mode `SSP` holds the supervisor one.

- An exception out of user mode: `USP = A7`, `A7 = SSP` (two micro-ops in
  `EXC`, skipped when S was already 1).
- SR written with S going from 1 to 0 (RTE, MOVE to SR, ANDI and EORI to
  SR): `SSP = A7`, `A7 = USP` (two micro-ops in `SRFIN`). A flag in
  `cc_flags` (`sdrop`) remembers that the write cleared S.

The other way is to choose the entry by S in the register number select
(`rsel` in `cc_core.v`): no micro-ops, but a term from S in front of
both read addresses and the write address of the LUT RAM. That select is
the first stage of the core's longest path (section 12: 3.0 ns of 18).
The move costs nothing in logic or timing and four micro-ops in a round
trip through an exception, where a frame of three or four pushes and a
refetch are paid anyway. So the move. M is kept as a bit of SR and does
nothing, as on TG68K: there is one supervisor stack.

### 14.3 Privilege

Two checks, both from registers:

- **At dispatch**, for the rows of the decode ROM that are privileged as a
  whole (`priv`: MOVE to SR, MOVE from SR): the dispatch goes to `PRIV`
  ($012) as it goes to `ILL` ($010) for a bad addressing mode. A bad mode
  wins over privilege, as on TG68K.
- **In a micro-op** (`misc=PRIV`, and `misc=SRI` at word size), where the
  row is shared with instructions that are not privileged: MOVE USP,
  RESET, STOP, RTE and MOVEC among $4E40-$4E7F, and the immediates to SR,
  which share ANDI's, ORI's and EORI's rows. In user mode the micro-op
  writes no register and the sequencer goes to `PRIV`, the same way it
  goes to `ILL` for a micro-op that finds something illegal. Such a
  micro-op is an instruction's first and takes no words, so `IPC - 2` is
  still the instruction's address.

`#imm` as the "destination" of ANDI, ORI and EORI (byte: CCR, word: SR)
is decode EA code 8: as code 5, but mode 7.4 is allowed and goes to the
table's fourth slot. One micro-op serves the six (`misc=SRI`: the result
goes to CCR at byte size, to SR at word size).

### 14.4 The frame builder, and the causes

One routine, `EXC`. A cause sets the vector number and the format
(`misc=VECK` with `k`, or `VECT` for TRAP #n), T1 = the PC for the frame
and, for format $2, T3 = the instruction's address, and jumps there.
`EXC`: T2 = SR; S = 1, T1 = 0; the stack pointers change places if S was
0; push the address (format $2 only), the format word, the PC, T2; read
the vector at VBR + 4 x number; refetch. 9 to 12 micro-ops and the
refetch.

| cause | vector | format | PC in the frame | how it is raised |
| --- | --- | --- | --- | --- |
| illegal instruction | 4 | $0 | the instruction | dispatch (no row, a mode the row refuses), or a micro-op (`ill`: a 68020 extension word not written yet, MOVEC with an unknown register) |
| zero divide | 5 | $2 | the next | microcode: the divisor's Z (DIVU.W and DIVS.W only; the divider is stage A2) |
| CHK | 6 | $2 | the next | microcode: condition `CHK` after the compare |
| TRAPV, TRAPcc | 7 | $2 | the next (after TRAPcc's operand) | microcode: V, or the instruction's condition |
| privilege violation | 8 | $0 | the instruction | section 14.3 |
| trace | 9 | $2 | the next instruction | dispatch, below |
| line A, line F | 10, 11 | $0 | the instruction | decode rows of their own |
| TRAP #n | 32 + n | $0 | the next | microcode |

Not built: bus error and address error (no `berr` ports yet), interrupts
and the spurious interrupt (stage A2; `irq_pend` is still unused), format
error (TG68K has none, below).

**Trace.** `tpa` in `cc_seq.v` says the instruction dispatched last is to
be traced: it takes T at that instruction's dispatch. The next dispatch
is then the trace exception's (`TRACE`, $014): it takes no word, so PC is
still the next instruction, and IPC is loaded with the traced
instruction's (`opc1`), for the frame's address field. Three things make
"T at the dispatch" the same as "T at the start of the instruction":

- an instruction that writes SR does not end with an early dispatch but
  with a refetch (`SRFIN`), so the next instruction is dispatched after
  the write;
- a one-micro-op instruction is dispatched past before it runs (section
  13). If it then redirects (a taken Bcc), the trace dispatch behind it is
  thrown away with everything else, and the redirect puts `tpa` back
  from `tr_run`, the same flag kept beside IR;
- illegal, privilege, line A and line F clear it (`misc=NOTRC`), TRAP,
  TRAPV, TRAPcc, CHK and the zero divide do not: after those the trace
  exception is taken at the first dispatch in the handler, with the
  handler's address as its PC.

The refetch after a write of SR costs three empty micro-ops. It is also
what makes the privilege check at dispatch see the new S.

### 14.5 RTE, the SR instructions, MOVEC

- **RTE** reads SR, PC and the format word from the supervisor stack,
  pops four more bytes if the format is $2, then writes SR and goes
  through `SRFIN`.
- **MOVE to SR, ANDI / ORI / EORI to SR and to CCR, MOVE from SR
  (privileged), MOVE from CCR, MOVE to CCR, MOVE USP, RTR, RTD.**
- **MOVEC**, both ways: SFC and DFC (3 bits each) and CACR are registers
  in `cc_flags`, read through one B input (`b=CREG`) and written by
  `misc=CREGW`, both by the register number in the extension word; USP
  and VBR are in bank 1 of the register file, and the microcode branches
  to them on two conditions, so the register number select has no new
  input. VBR is cleared by the reset routine (the register file has no
  reset).

### 14.6 Where this follows TG68K and not the 68020

The tests compare with TG68K (`sim/run.sh isa` and `sup`), so each of
these is deliberate. A program written for a real 68020 could see them.

| | TG68K, and this core | 68020 |
| --- | --- | --- |
| M (SR bit 12) | stored, read back, does nothing; one supervisor stack | chooses the master or interrupt stack |
| T0 (SR bit 14) | stored, read back, does nothing | trace on change of flow |
| T0 and M at an exception | unchanged (only T1 is cleared, S set) | T0 and T1 cleared; M cleared by an interrupt |
| MOVEC MSP, ISP, CAAR | accepted; read 0, a write does nothing | registers |
| MOVEC with another register number | illegal instruction; in user mode the privilege violation comes first | the same |
| RTE, format not $0 or $2 | taken as $0 (8 bytes); **no format error exception** | formats $1, $9, $A, $B have their own lengths; anything else is a format error (vector 14) |
| CHK's flags | N and Z from Dn, V = C = 0, with or without the trap | N by the manual, the others undefined |
| zero divide's flags | N = 0, Z = 1, V = C = 0 | undefined |
| line F: $Fx00-$Fx3F with bits 8-6 = 100 (cpSAVE) and an alterable control mode or -(An); 101 (cpRESTORE) and a control mode or (An)+ | the privilege violation in user mode; line F in supervisor mode, but cpRESTORE d16(An) of coprocessors 1 and 2, which is an illegal instruction (vector 4) | line F, or the coprocessor protocol |
| MOVE from SR | privileged | privileged (the same; not so on a 68000) |
| trace | on T1 as it was at the start of the instruction; not after an illegal, privileged or line A / F instruction; after TRAP and the like, at the handler's first instruction | the same in substance |
| bus error frame | TG68K's own (not built here yet) | format $A or $B |

RESET and STOP are not written (stage A2): in user mode they are the
privilege violation already, in supervisor mode still an illegal
instruction.

### 14.7 What the tests are

- `sim/run.sh isa`: `tg68/sim/gen_isa.py`'s forms in `sim/isa_forms.txt`,
  now with `trap`, `bcc.s+trap`, `chk.w`, `chk.l`, `move ccr/sr`,
  `andi/ori/eori ccr`, `rtr` and `rtd`. That generator stays in
  supervisor mode and its handler records two words.
- `sim/run.sh sup`: `sim/gen_sup.py`, written for this stage, the same
  shape of program run on both cores. Its handlers copy each frame and
  USP into the compared memory. 13 kinds of case: SR and CCR written and
  read, privileged instructions in user mode, user mode's own stack,
  every cause from both modes, RTE from hand-built frames of all 16
  format numbers to either mode, trace over straight code, branches,
  calls, traps and writes of SR, MOVEC of every register and of unknown
  ones (also with VBR moved to a second vector table), CHK, the zero
  divide.
- `sim/mutants.py`: 21 single changes to the new logic, each run against
  both tests.
