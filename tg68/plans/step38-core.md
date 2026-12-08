# Step 38: fewer core steps (the big push)

Status: **building** (8 December 2026). Glen: "please make all possible
performance gains to the core ... I'd like to give it a big push here"
(several changes together, accepting the risk). Branch `step38-core`,
from `main` (v2.2).

## Measured first (v2.2, bench c, `-DOPHIST -DOPTRACE`)

7,379 instructions, 13,314 kernel steps (1.80 each),
55,056 clocks. Most instructions are 1 step; the gains are in the steps
that carry no bus cycle or split a transfer. Weighted by occurrence
(`OPTRACE`: every step of the first two of each opcode):

| pattern | share of steps | where |
| --- | --- | --- |
| no-bus step that writes an address result (`lea`, `pea`, `jsr`) | 2.0% | kernel, needs a second adder (the one adder is the bus address in every step) |
| indexed addressing's second add (`ld_AnXn2`) | 1.1% | kernel datapath (the index register is read a step after the brief word) |
| `movem` setup and finishing steps | 1.1% | kernel (`movem1` / the final `state="01"` writeback) |
| 32-bit extension words split at 2 mod 4 | 1.0% | kernel offer + adapter |
| read-modify-write ALU step | 0.3% | not worth it |

bench op: `divu.w` / `divs.w` 18 steps (72 clocks), `.l` 36 (144): the
divider is one quotient bit a step. Dhrystone (SysInfo) and Frontier's
perspective maths divide; bench c hardly does.

Not possible without pipelining: loads / stores at 2 steps (one bus
access per step), `rts` (the target is only known after the read), the
untaken branch (step 28: its flags are written on the decode edge).

## Items

1. **32-bit extension words as one pair at 2 mod 4** (kernel change 9,
   adapter `IPAIR2`). Done.
2. **A radix-4 divider** (kernel change 10). Done.
3. Next candidates, in order: `jsr` (the PC from the register / the
   absolute address while the push runs), `movem`'s first no-bus step,
   radix 8 for the divider.

## Tests

`sh sim/run.sh isa` (1,830 cases against the v2.1 core: results equal,
steps may fall); a divide stress test (`gen_isa.py --only div --seed 7
--n 500`: 4,000 cases incl. 1,000 targeted signed divides, reference made
on the v2.2 core); bus, top, fastmem, every bench; a build.

## Log

- Toolchain after the container restart: gcc-m68k-linux-gnu and ghdl
  4.1.0 reinstalled; `gen_tg68.sh 1` reproduces v2.2's b1 netlist byte
  for byte.
- **Item 1** (commit 78194a9): kernel change 9 lets `ext32_cand` offer the
  pair at any even address; the instruction cache's even bank reads the
  next row for an address at 2 mod 4 (`ic_ra_e`), fetch lookups and
  `k_pcand` accept the pair there (not across a 1 KB block). Misses stay
  narrow (`k_rpair` pairs at 0 mod 4 only). isa 0 differ, 53 cases in
  fewer steps; **bench c 55,320 -> 55,092 clocks (-0.41%)**; bus, top,
  fastmem PASS.
- **Item 2** (commit 145290d): div3 and div4 do two restoring stages a
  step (`div_sub2` / `div_bit2` / `div_quot2` in TG68K_ALU); div4 runs 6
  / 14 steps (`set_rot_cnt` 6 / 14, were 13 / 29): div2 1 + div3 2 + div4
  2 x 6 / 14 + div_end1 1 = 16 / 32 bits. **divu.w / divs.w 18 -> 11
  steps, .l 36 -> 21.** isa 0 differ (107 cases fewer steps in all).
  Divide stress: 4,000 cases, 0 differ, 3,954 fewer steps (the rest
  divide by zero). Mutants: the overflow check's nonzero tracking without
  the second stage's bit: equivalent (a wrong sign with a nonzero
  quotient needs the top quotient bit, which div2 makes, single stage),
  so not caught, rightly; the second stage's negative-divisor arithmetic
  wrong: **caught, 492 differ**.
- Regression (items 1 + 2): bus, top, fastmem, every bench PASS; isa 0
  differ (a first run showed 311: the targeted divide forms had changed
  the default program; they now exist only with `--only`, and the default
  program is byte-identical to the original).
- Build (items 1 + 2): running.
