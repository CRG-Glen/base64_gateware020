# Step 38: fewer core steps (the big push)

Status: **done, released as v2.2** (9 December 2026; Glen had not
published the first v2.2 candidate, so step 38 replaces it). Glen: "please make all possible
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
3. **`lea` / `pea` / `jsr` / `jmp`: the address on a second adder**
   (kernel change 11). Done.
4. **Brief-format indexing in `ld_AnXn1` / `st_AnXn1`** (kernel change
   12). Done.
5. **`jsr (An)` pushes in the step after its decode** (kernel change 13).
   Done.
6. **`movem` (An), (An)+, -(An): the first transfer in `movem1`**
   (kernel change 14). Done.
7. **`movem` ends at its last transfer** (kernel change 15; not (An)+
   loads). Done.
8. **Radix 8 for the divider** (kernel change 16). Done.
9. **The PC's +4 selected after the adder** (kernel change 17, timing
   only). Done.
10. Left: the untaken branches' no-bus step (300 of bench c's 602
   remaining no-bus steps: step 28, needs the flags a step early); unlk
   (needs a second register write port); link (one step, not in bench c);
   the read-modify-write ALU step (the ALU into the write data path).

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
- Build (items 1 + 2, `--kopt-on`, patched nextpnr): 7 of 8 seeds pass
  (seed 3: clkena -> kernel -0.47 ns); best seed 4, 22x 1.573x (v2.2's
  release seed: 1.609x); the divider's second stage is not near critical.
- **Item 3** (commit e3edc01): kernel change 11. Measured first: a test
  bench check on the unchanged core (`tb_isa.sv`, `-DEA2CHK`) computed the
  address in the last address step (`ld_nn`, `ld_dAn1`, `ld_AnXn2`) from
  that step's values and compared it with the next step's address: 9,600
  steps, 0 differ once the base is An on the second read port in
  `ld_AnXn2` (pea and jsr now set `source_lowbits`, as lea did) and a
  two-step abs.l is taken at its second step. Then `ea2` (base + the
  displacement, a second adder) ends lea there, sets up pea's and jsr's
  push, loads the PC for jsr and jmp; `exec(get_ea_now)` is masked for the
  following step. New `gen_isa.py --only ea2` forms: jsr / jmp through
  every control mode (the base set up in the case). Targeted run
  (`--seed 3 --n 300 --only ea2,lea,pea,jsr,jmp`, 2,100 cases, reference
  on the item 1 + 2 core): 0 differ, every case fewer steps. isa 0 differ;
  bus, top, fastmem PASS; **bench c 55,092 -> 54,036 clocks (-1.9%)**;
  bench op lea 4(a0),a1 3 -> 2 steps. Mutants (targeted run): no
  `exec(get_ea_now)` mask, no lea result (`use_direct_data`), base from
  the wrong port, no An on the second port: all caught.
- Build (items 1-4, commit 397b5dd): **8 of 8 seeds pass** at 12x; best
  22x 1.695x (seed 5), set by adapter 1T paths (early fetch address ->
  icache 10.86 ns, icache/direct -> read-data latch 10.80 ns), not the
  kernel: kernel -> kernel 38.94 ns of 4T (1.52x at 22x), the old
  register file -> address adder -> ALU -> register file loop, not the
  new adders.
- **Item 4** (commit 397b5dd): kernel change 12. Xn from a third
  register-file read port addressed by the brief word (registered at the
  decode), scaled and sign-extended as `briefdata`, plus d8, in
  `ld_AnXn1` / `st_AnXn1`, which then do what `ld_AnXn2` / `st_AnXn2` did;
  full-format extensions keep the old path. Targeted runs against the
  item 3 core: every form with an `<ea>` (8,760 cases in two halves; one
  run of all of them hit tb_isa's 60M-clock limit), 0 differ, 807 fewer
  steps; `--only idxw` (new: word indexes whose register's upper half is
  not the sign of the lower half; the generator's index registers are
  small, so .w and .l agreed everywhere else) 400 cases, 0 differ. isa 0
  differ; bus, top, fastmem PASS; **bench c 54,036 -> 53,412 clocks
  (-1.2%)**; bench op `move.l (a0,d3.w*4),d1` 4 -> 3 steps. Mutants: the
  scale wrong: caught (39 differ); the word index's sign from the upper
  half: caught only by `idxw` (348 differ); the base from the first read
  port in `ld_AnXn1`: equivalent (both ports hold An in that step); no
  `hold_dwr` in `st_AnXn1`: equivalent here (it matters for a write split
  over two steps).
- **Item 5** (commit b5cfaea): kernel change 13. jsr (An): the decode sets
  up the push, the push step loads the PC from An (second read port) and,
  once the push is done, the next fetch address; a split push's second
  half fetches at the new PC (the first try loaded the fetch address in the
  first half and sent the second half of the push to the target: caught
  by the `jsr/rts` form). Targeted (`ea2,jsr,jmp,bsr,rtd,rtr,pea,lea,link`,
  3,600 cases): 0 differ. isa 0 differ; bus, top, fastmem PASS; **bench c
  53,412 -> 53,208 clocks (-0.4%)**. Mutants: no PC load: caught (34
  differ); no fetch-address load: not caught by tb_isa (its bus is the
  68000-style one, every push splits), caught by bench c (checksum). The
  same holds for change 11's pushes: paired pushes are covered by bench
  c / top / fastmem, not by tb_isa.
- Build (items 1-5, commit b5cfaea): 5 of 8 pass (3 fail adapter 1T
  paths by -0.02 to -0.52 ns); best 22x 1.676x (seed 1).
- **Item 6** (commit 483c909): kernel change 14. Measured first
  (`tb_isa.sv -DMOVEMCHK` on the item 5 core): movem1 already has the first
  transfer's address (An on the first read port for (An) / (An)+, the
  address ALU's An - size for -(An)) and the An - size the 68020 writes for
  -(An): 402 cases, 0 differ. movem1 now sets up the first transfer;
  -(An) writes An at its end (`movem_an_now`, Wwrena and Lwrena). Targeted
  (`movem,x;,link,cas`, 3,500 cases): 0 differ, 697 fewer steps. isa 0
  differ; bus, top, fastmem PASS; **bench c 53,208 -> 52,872 (-0.6%)**.
  Mutants: no An write: caught (39 differ); the address ALU's sum not
  selected: equivalent on a 68020 (the An write makes the base right; kept
  for 68000 mode).
- **Item 7** (commit 1fe1272): kernel change 15. The last transfer ends
  the instruction, except (An)+ loads (two register writes). For -(An)
  stores the An write-back (memaddr, unchanged by the old no-bus step)
  moves to the next step: its register is An (not the stored one) and its
  fetch address the PC's (not the address ALU's next one). Targeted 3,500
  cases 0 differ; isa 0 differ; bus, top, fastmem PASS; **bench c 52,872
  -> 52,740 (-0.25%)**; bench op movem 15 regs out + in 38 -> 35 steps.
  Mutants: write-back to the stored register: caught (190 differ); the
  fetch at the next transfer address: caught (hang).
- Build (items 1-7, commit 1fe1272): **8 of 8 pass**; best 22x 1.603x
  (seed 7), set by a kernel path for the first time in this step:
  long_ack -> ext32_ack -> the PC's +2/+4 adder -> the fetch-address mux
  (two more inputs since changes 11-15) -> memaddr_delta_rega, 20.54 ns
  of 2T. Hence item 9.
- **Item 8** (commit 0b61198): kernel change 16, a third restoring stage.
  div3 two bits (word) or three (long), div4 three: **divu/divs.w 11 -> 9
  steps, .l 21 -> 16** (v2.2: 18 / 36). Divide and multiply stress
  (`--only div` seed 7 and `div,mul` seed 13, 10,000 cases against the
  item 7 core): 0 differ. isa 0 differ; bus, top, fastmem PASS. Mutants:
  the third stage's negative-divisor arithmetic: caught (863 differ); its
  bit in the overflow tracking: equivalent, as for change 10.
- **Item 9** (commit 9abe610): kernel change 17, timing only:
  TG68_PC + 4 on its own adder, ext32_ack selects after the adders (the
  condition the old X"00000004" was reached under is `pc4_sel`).
  Behaviour-neutral: isa, bus, top, fastmem and bench c step and clock
  counts identical. Mutant (never +4): caught by bench c.
- Build (items 1-9, commit 9abe610): seeds 1-8: 7 of 8 pass, best 1.690x
  (adapter ctrl -> logic 10.82 ns, placement); adapter->kernel -> kernel
  down from 20.54 to 16.98 ns (change 17 did its job). Seeds 9-16 on the
  same netlist (`--skip-synth`): 7 of 8 pass; **seed 9: worst 1T +1.13 ns,
  1.19x / 1.49x / 1.638x at 16x / 20x / 22x**, packaged as
  `bitstreams/step38_core/`. 14 of 16 pass in all (the two fails are
  adapter ctrl -> logic, -0.32 and -0.03 ns).
- Summary against v2.2 (sim): bench c 55,320 -> 52,740 clocks (-4.7%);
  bench op: lea d16(An) 3 -> 2 steps, an indexed load 4 -> 3, movem 15
  out + in 38 -> 35, divu/divs.w 18 -> 9, .l 36 -> 16.
- **Glen's run (9 December 2026), seed 9, all four speeds, no slips**
  (caches on / off; 12x / 16x / 20x / 22x): SysInfo 12608 / 16832 /
  21048 / 23156, off 5339 / 6515 / 7560 / 8071; AIBB 19.08 / 23.92 /
  29.82 / 32.76, off 8.89 / 11.05 / 13.79 / 14.76 MB/s; xSysInfo 22118 /
  29768 / 36868 / 40557, off 10721 / 12702 / 16647 / 18074; fast RAM
  26.51 / 32.75 / 41.00 / 44.95, off 23.86 / 29.38 / 36.61 / 39.97 MB/s;
  SD 2.0 / 2.2 / 2.7 / 3.0 MB/s; Frontier 30.5 / 34.4 / 37.0 / 37.8 fps,
  Frontier CPU 39.5 / 52.2 / 65.3 / 71.5 fps. Against the first v2.2
  candidate (caches on): SysInfo +5.5%, xSysInfo +3.5 to +5.6%, fast RAM
  +3.5%, Frontier +1.6 to +3.4%, Frontier CPU +5.7%, AIBB unchanged.
  Caches off: SysInfo -7.1 / +0.3 / -6.1 / -7.9%, xSysInfo +0.3 / -2.6 /
  +7.4 / -1.1%. bench c with the caches off (`bench coff`) on both cores:
  105,708 -> 103,440 clocks (-2.1%), so the board's cache-off readings
  are taken as the benchmarks' spread (it goes both ways at different
  speeds).
