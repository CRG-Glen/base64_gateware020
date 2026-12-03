# Step 28: untaken short branches in 1 step (measured, not worth building)

Status: **measured and dropped** (3 December 2026). Branch `step28-bnt`
(the measurement only), from `step27-dpred`. Glen chose it as the next
optimisation (estimate then: ~2.5% of bench c).

## Why it needs the condition at the decode

A Bcc.s runs: E0 opcode loaded (fetch of Bcc+2), E1 decode (the cycle
E1-E2 is internal, `bra1`), E2 the condition (`exe_condition`, from the
registered `Flags`); not taken: `setopcode` loads the next opcode from
`last_opc_read` at E2. Two steps. One step needs the condition at E1,
but the previous instruction's ALU writes `Flags` on that edge (26b's
analysis): the condition would have to come from the ALU's flag outputs,
behind the kernel's worst path (register file -> ALU -> flags). Only a
branch whose flags were settled before E1 could skip the second step.

## Measured (sim, `VLFLAGS="-DOPHIST -DBNTMEAS" sh run.sh bench c`)

| Bcc.s, timed pass | count | flags written on the decode edge |
| --- | --- | --- |
| not taken | 364 | 278 (76%) |
| taken | 769 | 247 |

Compiled code tests just before it branches (cmp / tst / subq), so 278
of the 364 untaken branches need the flags written that very edge. The
86 others could save one step each: 344 clocks of 57,012, **0.6%**, for a
kernel change that also needs a "no flag write pending" signal from the
execute stage at the decode. Not worth it; dropped. The probe stays in
tb_top.sv (`-DBNTMEAS`).
