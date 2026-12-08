# Step 29: jsr / rts (measured; the clocks are elsewhere)

Status: **measured** (3 December 2026), branch `step29-calls` (probes
only), from `step28-bnt`. Glen: "look at jsr/rts please".

## Where a call's clocks go (sim, `-DOPHIST -DCALLTRACE`, bench c)

| | steps (clocks) | total |
| --- | --- | --- |
| jsr (An) | decode, fetching the next word (4); internal, address = target (4); push the return address, a pair write (**5**); fetch the target (**5**) | 18 |
| jsr d16(pc) | + the extension word's fetch (4) | 22 |
| rts | decode, fetching the next word (4); pop, a pair read (4-5, predicted since step 27 when sequential); fetch the return address (**5**) | 13-14 |

The two 5-clock steps are not particular to calls:

- **Pair writes take 5 clocks** (FINISH): k_long_ack must be set two
  clocks before the kernel samples, so WR4's 4-clock posted write leaves
  pairs out. bench c: 755 pair writes (pushes, movem, move.l to memory).
  Step 27's T3 mechanism (an ack register loaded from the kernel's
  outputs two clocks after they moved, class R) would let a posted pair
  step at DECIDE: up to **755 clocks, 1.3%** of bench c, adapter only.
- **A fetch after a jump takes 5 clocks** (the fetch predictor guessed
  the next word; CCMP decides). `-DJUMPMEAS`: 986 such fetches in bench
  c: taken bra/bcc **770**, jsr 109, rts 109 (jmp, bsr, dbcc 0). The new
  address is the kernel's PC register (`TG68_PC`, or `br_tgt` for 26b's
  branch fetch), final just after the step, about a clock before the
  kernel's address output (up to 14.5 ns): read from a register, the
  instruction cache could be looked up a clock earlier (at T2), its tag
  registered at T3, and DECIDE decide the hit from registers as CCMP does
  now: up to **986 clocks, 1.7%**, for every taken branch, call, return
  and jump. Needs the PC (and br_tgt) as kernel outputs (a small marked
  kernel change) and a new adapter lookup path.
- Shortening the calls themselves (the internal step of jsr, the useless
  next-word fetch in rts's decode): about 109 x 4 clocks each, ~1.5%
  together, by changing the kernel's micro-sequences: the riskiest of
  the three.
