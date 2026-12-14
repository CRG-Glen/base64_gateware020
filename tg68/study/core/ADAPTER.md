# The adapter for the compact core (study, phase 4)

14 December 2026. A design on paper, with three measurements behind it
(sections 5 to 7). Nothing in `rtl/` is changed. The reference for
today's adapter is `rtl/base64_tg68/tg68_bus.v` (v2.2); names in
`code style` are its signals unless they start with `f_`, `d_` or `cc_`,
which are the soft core's (`study/core/rtl/`).

## 1. Summary

- **The approach.** Keep `tg68_bus.v`'s memory side as it is: the two
  caches, the direct SDRAM port, the 68000-style bus cycle and the cache
  rules. Take out the part that steps the kernel. Put two small engines
  in its place, one for the core's fetch port and one for its data port.
  Each engine looks its cache up on every micro-op and goes to the SDRAM
  or the bus only on a miss.
- **A cache hit costs the core nothing.** The core gives the address at
  the end of one micro-op and samples the answer at the end of the next.
  The RAM read and the tag compare fit in those two clocks. Routed with
  the real RAMs and compares on the core's ports, the worst path is 21.1
  to 22.1 ns against 23.5 ns at 12x, on four seeds of four (section 6).
- **Real latencies change bench c very little.** With the caches, the
  SDRAM's open rows, posted writes and the bus modelled, the timed pass
  is **4.33 clocks an instruction** (4.37 with the flat latency of phase
  3). TG68K v2.2 is 7.03. The pass has 83 misses in about 12,700
  accesses; TG68K's own run has 57.
- **If a data-cache hit needed four clocks, not two:** 4.88. If every
  hit did: 5.32. With the caches off: 7.1 to 8.8, against TG68K's 14.2.
- **The clock-enable form closes.** Phase register to every enable: 6.6
  to 8.0 ns against one clock (11.75 ns), four seeds. The two-clock paths
  in the same build: 18.8 to 19.8 ns.
- **Size.** Today's adapter is 1,805 LUT4 (v2.2, synthesized alone). The
  new one is estimated at 1,300 to 1,600.

## 2. What stays, what goes

### 2.1 Stays as it is

| part of `tg68_bus.v` | why it does not change |
| --- | --- |
| The cache RAMs: two banks each (even and odd words), 2,048 entries a bank, a 16-bit word and a 14-bit tag (`ic_data_e/o`, `ic_tag_e/o`, `g_dcache`) | The core's ports ask for one or two words; the banks give an aligned pair in one read. |
| What is cacheable (`ic_ok`, `ic_chip`, `k_fast`, `k_rom`, the tag layout in `tag_of`) | A property of the memory map, not of the core. |
| The flush sweep and its triggers (`flush_ev`: reset, the RESET instruction, a MapROM switch, CACR CI/CEI) | The core gives `cacr[3:0]` as TG68K does. Its CI and CEI bits must stay up for one micro-op after the MOVEC, as kernel change 3 does today. |
| CACR EI switches both caches, FI freezes the instruction cache | The same four bits. |
| Write-through: a whole word written to fast RAM goes into the data cache, a byte write or a MapROM load drops the entry (`pw_upd`, `pw_dc`) | The rules are about memory. |
| IC KEEP (step 17): a write drops an instruction-cache entry only if it holds the written address or a Chip RAM mirror of it (`iw_keep`) | It needs the tag at the written row. The data engine reads the instruction cache's tag RAM at the write's row in the clock the write is taken (section 3.3). |
| The direct SDRAM port (`dp_req`, `dp_we`, `dp_pair`, `dp_wdata`, `dp_wdata_lo`, `dp_be`, `dp_ack`, `dp_rdata`), one request in flight (`dp_busy`), the early request rule (`dp_eok`, step 32), the placed capture flip-flops (step 26d) | `fastmem_zii` and `sdram_ctrl` are not touched. The SDRAM pin timing is the placed flip-flops' and stays signed off as today. |
| Pair reads and pair writes (steps 8, 9, 26c), the next-word prefetch and its one-word buffer (`pf_a`, `pf_d`, `pf_valid`, steps 10 and 11) | Section 4 says why the prefetch is still worth having. |
| The 68000-style cycle: `Q_SETUP`, `Q_WDS`, `Q_WAIT`, `Q_LATCH`, the strobe pipeline, `ADDR_SETUP`, `WDS_DELAY`, `DATA_DELAY`, the 100 ms watchdog (`stalled`) | Everything behind it (the bridge to the 7 MHz grid, the Chip RAM write buffer, autoconfig, the SD card, the ROM board) sees the same cycle. |
| Bus hand-over and hold: `BRn`, `BGn`, `BGACKn`, `HALTn`, `bus_free`, `cyc_idle` | The Chip RAM write buffer holds the CPU through `BRn` (`tg_br_n` in the top level) and the speed switch through `HALTn`. Both only stop new cycles. |
| The step 18 counters (`perf_ev`) | Events of the memory side. The kernel-step events get new meanings. |

The Chip RAM write buffer is in the top level, behind the 68000-style
cycle, so it does not change either. Nor do MapROM (`mr_load`,
`mr_active`), the speed switch, the 7 MHz aligner and the slaves.

### 2.2 Goes

| part | why it is not needed |
| --- | --- |
| `STEP`, `SETTLE`, `Q_SETTLE`, `Q_DECIDE`, `step()`, `cnt_ok`, `internal_step`, `k_skip` | The core runs by itself and waits when an answer is not there (`hold` in `cc_core.v`). |
| `k_clkena`, `k_step`, `k_clkena_lw`, `k_clkena_lw2_n`, `k_clkena_lw3` (kernel changes 2, 4, 5) | The core makes its own enable from a phase register. |
| The seven data registers into the kernel and their selects (`k_din`, `k_din_ce/co`, `k_din_lo`, `k_din_dw`, `k_din_fp`, `k_din_ef`, `k_din_q1/q2`, `k_din_sel/hsel/dsel/psel/esel`) | Two data buses, `f_data` and `d_rdata`, each a two-way choice: the cache's words or the miss register. |
| `k_long_cand`, `k_long_ack`, `k_long_ack_p`, `k_long_ack_w`, `k_longword` | The core asks for a size. A pair is the adapter's own matter. |
| Fetch predictor (step 15: `fp_a`, `fp_ac`, `fp_v`, `fp_ok`, `fp_rsel_n`), its pair rule (step 21), early fetch (step 31: `ef_*`, `k_addr_e`, kernel change 8), step 34's folded terms | The core's fetch unit gives the next fetch address itself, a micro-op ahead (`f_addr`). |
| Data-read predictor (step 27: `dp_a`, `dp_a1`, `dp_ro`, `dp_re`, `dp_am`, `dp_sgo`, `dp_rsel`) | The core gives the data address before the access starts (`d_addr_n`), so every data read is looked up early, not only a predicted one. |
| Writes that step at DECIDE (steps 20 and 30: `WR4`, `WPA4`, `pw2_land`) | A store is posted by construction: the core's micro-op ends, the write goes on behind it. |
| The speculative SDRAM read beside a data-cache lookup (`dp_spec`) | Section 4: with a two-clock micro-op it gains nothing, and it keeps the port busy after every hit. |
| `check_timing.py`'s kernel classes (kernel 4T, kernel -> logic 3T, adapter -> kernel 2T, class R) | One two-clock class for the core, one one-clock class for the phase register (section 7). |

## 3. The design

### 3.1 The core's ports

As phase 3 built them (`ARCH.md` section 13), with four additions marked
**new**. Everything changes and is sampled only at a clock with `ce`.

| port | direction | meaning |
| --- | --- | --- |
| `f_addr[30:0]` | out, combinational | The word address the fetch unit wants next: the queue's end, or the address unit's result on a redirect. |
| `f_data[31:0]`, `f_valid[1:0]` | in | 0, 1 or 2 words at the last `f_addr`. They stay until `f_addr` changes. |
| `f_need` | out, **new** | The decoder is waiting for a word (`qeff > qcnt`). A fetch that needs the motherboard starts only with it (3.4). |
| `d_addr_n[31:0]` | out, combinational, **new** (built for section 6's probe) | The address of an access that starts at this edge: `d_addr` a micro-op early. The data cache's read address. |
| `d_req`, `d_we`, `d_size[1:0]`, `d_addr[31:0]`, `d_wdata[31:0]` | out, registers | The access, held until `d_done`. A byte address of any alignment; data left-aligned. |
| `d_done`, `d_rdata[31:0]` | in | The answer. |
| `f_berr`, `d_berr` | in, **new** | The cycle ended with BERR. The core takes the bus error exception (not written yet). |
| `fc[2:0]` | out, **new** (today only `sup`) | Function code for the bus cycle: supervisor or user, program or data, 7 for an interrupt acknowledge. |
| `ipl[2:0]` | in | Sampled by the adapter at a clock with `ce`, as `k_ipl` is at a step today. Autovectors come from the core, as in TG68K: the bridge sees no acknowledge cycle. |
| `cacr[3:0]`, reset out | out | As TG68K's `cacr` and `nresetout`. |

### 3.2 The fetch engine

On every clock with `ce`:

1. Both banks of the instruction cache read row `f_addr[11:1]`. The
   address is combinational from the core, so the path core -> RAM
   address has the micro-op's two clocks. This is step 6's early lookup,
   with the address coming a micro-op early and not two clocks after a
   step.
2. In the next two clocks the tags are compared with the tag of the
   registered address, and `f_valid` and `f_data` go to the core: two
   words when both banks hit at an even word address, one when only the
   asked word hits.
3. The core samples at the next clock with `ce`. Nothing in the adapter
   is registered between the RAM and the core. A register after the RAM
   would leave the compare and the core's queue logic one clock, and
   today's adapter shows that a compare behind the RAM does not fit one
   clock (the note at `ef_tq`: 3 ns over).

On a miss, a small state machine (the fetch engine's own, four states):

- **Fast RAM or MapROM:** a direct read, as a pair at an even word
  address (`dp_pair`). Both words go to the cache through the fill
  registers (`ic_wa`, `ic_wt`, `ic_wd`, then the pair's second word as
  `pf_fill` does today) and to the core from the capture registers.
- **Anything else:** one 68000-style cycle, only when `f_need` is set
  (3.4). Chip RAM code fills the cache, as since step 11.
- **A redirect while a miss is in flight:** the read finishes and fills
  the cache. Its data are not offered to the core: the engine compares
  the address it read with `f_addr` before it sets its valid bit.

### 3.3 The data engine

- **Lookup.** Both banks of the data cache read from `d_addr_n` on every
  clock with `ce`, the even bank one row on at 2 mod 4 (step 26c's
  `dc_ra_ke`). When `d_req` is set at that edge the RAM outputs are
  already this access's.
- **Read hit:** `d_done` in the access's first micro-op. A byte, a word
  or a long that lies in two neighbouring words is one lookup. A long at
  an odd address is three words: two lookups, four clocks.
- **Read miss:** a direct read (a pair for two words) or a bus cycle,
  then the fill and the next-word prefetch, as `Q_DWAIT`, `Q_DDATA` and
  `Q_DDATA2` do today.
- **Write to fast RAM:** the address and the data go into the port's
  registers (`dp_wdata`, `dp_wdata_lo`, `dp_be`, `dp_pair`) and `d_done`
  is given at once. The cache updates a clock later from those
  registers, as `pw_upd` and `pw_upd2` do. If the port is busy the write
  waits for it. Measured on bench c: 15 of 1,128 writes wait, 19 clocks
  in all (section 5), so no write queue is needed.
- **Write anywhere else:** a 68000-style cycle. The top level's write
  buffer ends a Chip RAM write early, as today.
- **An access in two parts** (a word or a long across a 1 KB boundary of
  the SDRAM, an odd address, any long outside fast RAM): the engine runs
  the parts one after the other and assembles `d_rdata`. Phase 2 had
  this in the core. It is the one piece of new logic with no model in
  `tg68_bus.v`: TG68K's kernel does its own splitting.
- **IC KEEP.** The instruction cache's tag RAM has one read port, which
  today reads the kernel's address at DECIDE for fetches and writes
  alike. Now it reads `f_addr`, and the data engine needs the tag at the
  written row. A write takes the read port for one clock, in the clock
  `d_req` arrives, and the fetch engine's lookup repeats if it was
  displaced. The alternative is v2.0's rule (every write drops the
  entry at its index), which costs speed on code that pushes while it
  runs (step 17 measured it).

### 3.4 Sharing the SDRAM port and the bus

One SDRAM request and one bus cycle at a time, as today. When both
engines want one:

- **Data first.** A data access is an instruction that is executing. A
  fetch is ahead of need by up to three words.
- **Fetches from the motherboard only on `f_need`.** The queue reads up
  to four words past the instruction it is decoding. In fast RAM that is
  harmless: the bench c run reads past the end of the code into the
  program's data on every pass. On the motherboard it would be a 46-clock
  cycle for words that may never run, and beyond the end of a routine
  there could be a register that reacts to being read. With `f_need` the
  bus sees only words the decoder asked for, which is what a 68000's
  prefetch gives the Amiga.
- **A fetch miss in fast RAM is started at once**, need or not. It keeps
  the port for 4 to 5 clocks. A data miss arriving then waits, as a miss
  waits in `Q_CFREE` today.

### 3.5 Rules that carry over, and two that are new

- A read after a posted write sees the written data: from the data
  cache (write-through), or from the SDRAM after the write (one request
  at a time), or from Chip RAM after the buffer has drained (`BRn`).
- The CPU is the only writer of fast RAM, so the caches and the prefetch
  buffer stay exact by dropping an entry or the buffer on a write to its
  word. Unchanged.
- **New: words already in the queue.** A write to an address whose word
  the fetch unit has taken is not seen by those words (up to three). A
  68020 behaves the same way with its pipe, and TG68K with the words it
  has stepped past, so correct programs already allow for it. A write
  to a word in flight between the cache and the queue is the case to
  test: the engine must drop its valid bit on a write to the address it
  is answering.
- **New: a micro-op boundary is not a bus boundary.** Today nothing in
  the adapter moves between a step and the next DECIDE. Now a fill, a
  posted write's cache update and a lookup can land on the same edge.
  The RAMs read before they write, so a lookup that reads a row on the
  edge a write lands there must repeat. `pw2_land`, `fp_bad`, `ef_bad1`
  and `dp_bad` handle the same thing today, one case at a time. The new
  adapter needs one rule for it (a compare of the write address with
  both lookup rows, registered), and assertions in the bench of the
  kind `fp_chk_bad` and `dp_chk_bad` are: every word handed to the core
  equals memory's word at that clock.

## 4. Which optimisations the core replaces

| step | what it did | with the soft core |
| --- | --- | --- |
| 6, early lookup | Cache RAMs read from the kernel's address a clock before DECIDE | Kept as an idea, and stronger: the address comes a micro-op early. |
| 7, 26c, 38: pairs | Two banks, pair hits at 0 and 2 mod 4 | Kept: the fetch queue takes two words a micro-op, and a long is one lookup. Without the 2 mod 4 row bench c is 4.37, not 4.33. |
| 8, 9, 30: pair writes and reads on the SDRAM | One request for an aligned long | Kept. |
| 10, 11: next-word prefetch | The word after a direct read, into a buffer and its cache | Kept. bench c takes 32 words from the buffer in the timed pass; with the caches off the buffer answers 384 of 3,318 fast RAM data reads (both passes). |
| 12: Chip RAM write buffer | Eight posted writes | Kept, untouched (top level). |
| 15, 21, 31, 34: fetch predictors | A sequential or early-addressed fetch hit in 4 clocks, not 5 | **Not needed.** The fetch queue is the predictor, and a hit is inside the micro-op. |
| 17: IC KEEP | A write keeps another address's code | Kept (3.3). |
| 20, 30: writes in 4 clocks | A posted write steps at DECIDE | **Not needed**: a store is one micro-op and does not wait. |
| 27: data-read predictor | A data read at the last address plus its size in 4 clocks | **Not needed**: every data read is looked up from `d_addr_n`. |
| speculative SDRAM read | A fast RAM read goes to the SDRAM beside the lookup | **Dropped.** The answer of a miss reaches the core at clock 6 either way, because the core samples every second clock (section 5.1). |
| 32: SDRAM request a clock sooner | `dp_eok` | Kept. |
| 36: registers off the hit compares | Timing | Not needed in that form; the compares are in a two-clock path. |
| kernel changes 2, 4, 5, 8 | Clock-enable copies, the early address | Gone with the kernel. |
| kernel changes 6, 9 to 17 (fast branches, the radix-8 divider, `ea2`, MOVEM) | Core speed | The soft core has its own answers. Two are open: a taken branch is still 8 clocks (level with TG68K), and the divider is not written. |

## 5. Latencies, and bench c with them

### 5.1 Clocks per access

Counted from the clock with `ce` at which the core gives the address (a
fetch) or sets `d_req` to the clock with `ce` at which it samples the
answer. At 12x; the core samples every second clock, so every number is
even.

| access | clocks | how |
| --- | --- | --- |
| instruction-cache hit | **2** | RAM read at clock 0, compare, sampled at clock 2. Inside the micro-op: no cost. Today 4 (predicted) or 5. |
| data-cache hit | **2** | The same, from `d_addr_n`. Today 4 or 5. Fallback if core -> RAM address does not close: read from `d_addr`'s register a clock later, **4**. |
| a long at an odd address, hit | 4 | Two lookups. |
| SDRAM read, the row open | **6** | Miss known at clock 1 to 2, request register set at 2, the controller's ack 3 clocks later (its quickest, as today), captured at 5, sampled at 6. A pair's second word arrives a clock later and still makes clock 6. |
| SDRAM read, another row in that bank | 10 | Precharge and activate: 4 more (`T_RP`, `T_RCD`). |
| the same at CAS latency 3 (16x and up) | 8 and 12 | One more clock, rounded up to the core's phase. |
| fast RAM write | **2** | Posted. The port is then busy for 3 clocks (4 for a pair, 4 more on a row change); an access that needs the SDRAM in that time waits. |
| Chip RAM, ROM without MapROM, I/O: a read or a fetch, per word | **about 46** | One 7 MHz bus cycle through the bridge. TG68K's bench c run: 8 such cycles, 358 clocks. The bridge sets this, not the core. A long is two cycles. |
| Chip RAM write | about 8, estimated | Into the top level's buffer, which then drains at about 48 clocks a write. Full buffer: the core waits for one to drain. |

Why the speculative read is gone: with it the request would go out at
clock 1 and the data would be captured at clock 4, but the core samples
at 4 only what was there before the edge, so it takes the data at 6.
Without it the data are captured at 5 and taken at 6.

### 5.2 The model

`study/core/sim/tb_cc.sv` has the model as an option (`+amodel=1`): two
caches of 4,096 words with tags, switched by the core's CACR EI; the
instruction cache also holds Chip RAM code; write-through and the drops
as in 2.1; the SDRAM with one open row a bank, one request at a time and
the latencies above; the next-word prefetch and its buffer; the
motherboard at 46 clocks a word behind an 8-entry write buffer. Its
parameters are plusargs (`+lhit +lhd +lsd +lrow +lchip +lcw +ldrain
+lwr +wq`). It is a model of latencies only: the data always come from
the bench's memory, so it cannot show a coherency bug.

Not in the model: refresh (about 1% of the SDRAM's time), IC KEEP's
displaced lookup, `f_need` (fetches past the code go to the SDRAM or the
bus at once: pessimistic), the 1 KB limits on pairs.

Reproduce, from `tg68/`:

```
AMODEL="+amodel=1" sh study/core/sim/run.sh c
AMODEL="+amodel=1 +lhd=4" sh study/core/sim/run.sh c
AMODEL="+amodel=1" CASD="--defsym NOCACHE=1" sh study/core/sim/run.sh c
```

### 5.3 Results (bench c, the timed pass, 7,382 instructions)

| case | soft core, clocks | per instruction | TG68K v2.2 | ratio |
| --- | --- | --- | --- | --- |
| flat latency 2 (phase 3) | 32,258 | 4.37 | 51,888 (7.03) | 0.62 |
| **the adapter model** | **31,972** | **4.33** | 7.03 | **0.62** |
| the model, SDRAM 2 clocks slower (CL3, or a slower miss path) | 32,088 | 4.35 | | 0.62 |
| the model, a data-cache hit in 4 clocks | 35,992 | 4.88 | | 0.69 |
| the model, every cache hit in 4 clocks | 39,290 | 5.32 | | 0.76 |
| the model with a one-entry write queue | 31,968 | 4.33 | | |
| caches off (`NOCACHE`), the model | 52,632 | 7.13 | 104,832 (14.2) | 0.50 |
| caches off, SDRAM 2 clocks slower | 65,170 | 8.83 | 14.2 | 0.62 |

The model is a little faster than the flat latency because the flat one
charged a long at 2 mod 4 two reads, and the real caches answer it in
one.

What the timed pass does in the model: 11,023 fetch requests, of which
10,981 hit, 31 go to the SDRAM and 11 to the bus (the loader's code in
low memory); 1,646 data reads, of which 1,594 hit (32 from the prefetch
buffer) and 52 go to the SDRAM; 1,128 writes to fast RAM, of which 15
wait for the port (19 clocks). TG68K's own run of the same pass
(`sim/tb_top.sv`, built into `build/study_tgbench/`): 52 data reads and
5 fetches from the SDRAM, 7 bus fetches, 78 clocks of writes waiting for
the port. **The data cache misses the same 52 reads in both**, which is
the check that the model's cache behaves like the real one. The soft
core has 26 more fetch misses: the queue reads past the end of the code
into data that the program writes, and each write drops the entry.

So for a program that runs from fast RAM with warm caches, the adapter's
real latencies cost nothing against phase 3's number. That was the
largest unknown of phase 3, and it rests on one thing: the hit inside
the micro-op (section 6).

Not measured: a program with its data in Chip RAM. There every data
access is a bus cycle of about 46 clocks for either core, so the gap
between the cores narrows towards 1 as the share of such accesses grows.
TG68K's `bench chip` has no soft-core counterpart yet.

## 6. Timing risk: the hit inside the micro-op

Two paths decide it:

- **into the RAM:** microinstruction register -> register number ->
  register file -> address unit -> `f_addr` or `d_addr_n` -> the cache
  RAMs' address pins (8 block RAMs a cache);
- **out of the RAM:** block RAM output -> tag compare -> `f_valid` ->
  the fetch unit's accept logic -> the next fetch address, which is
  `f_addr` again. For data: RAM -> compare -> `d_done` -> the core's
  hold.

**Measured.** `rtl/cc_wrapc.v` puts both caches' RAMs (tg68_bus.v's
geometry, 16 block RAMs) and both compares on the core's ports, with the
2 mod 4 row adder on both, a write-through port on the data cache and
fills from the wrapper. Misses are answered from registers. Divided-clock
form, as phase 3 (`sh study/core/scripts/pnr_cache.sh`, yowasp nextpnr
0.11, router1):

| seed | Fmax MHz | path ns | path |
| --- | --- | --- | --- |
| 1 | 47.16 | 21.20 | decode ROM -> dispatch -> flags -> the PC register |
| 2 | 45.78 | 21.84 | instruction cache RAM -> compare -> fetch unit -> next address -> instruction cache RAM |
| 3 | 45.21 | 22.12 | the same |
| 4 | 47.43 | 21.08 | the same |

**It closes on all four seeds at 12x (23.5 ns), with 1.4 to 2.4 ns to
spare.** The core alone had 3.2 to 4.9, so the caches take about 2 ns of
the margin. The longest path is the fetch loop, not a data path.

What this does and does not say:

- At 22x (12.82 ns) the ratio is 1.64 to 1.73. v2.2 ships at 1.638 and
  the highest ratio that has run on Glen's board is 1.674. So **12x, 16x
  and 20x look as safe as today; 22x is not shown.** The fetch loop is
  where to look: the probe has a row adder in front of the instruction
  cache's even bank that the core's fetch unit does not need (it takes
  one word from an odd word address anyway), and `f_valid` can go to the
  queue's count alone, with the data loaded without it (rule 3 of
  `CLAUDE.md`).
- The probe is not the adapter. The real one adds the miss registers'
  multiplexer on `f_data` and `d_rdata` (in the probe), the window
  decodes (registered beside the lookup, as `cc_want_k` is), the flush
  and CACR terms (registered: `ic_on_r`), and the repeat-on-write rule
  of 3.5. None is in the loop if built as today's are, but that is a
  claim until it is routed in the whole design, at 63% full less the
  cells the smaller core returns.
- If the data path into the RAM misses in the full design, the fallback
  is the 4-clock data hit: 4.88 clocks an instruction, still 0.69 of
  TG68K's.

## 7. Timing risk: the clock enable

Phase 3 routed the core on a divided clock. In the design it has the
fabric clock and an enable from a phase register (`ph` in `cc_core.v`),
and the path from that register to every enable has one clock.

Two changes to the study's RTL to measure it:

- `cc_core.v`: `run` was "this micro-op goes, and it is a clock with
  `ce`", and it also fed data paths (the redirect, the fetch unit's take
  count). It is now split: `go` has no phase in it and feeds everything
  that ends in a register with its own `ce`, or at a port; `run` (`ce &
  go`) feeds only the enables that have no `ce` of their own (the
  register file's write, the shifter, the multiplier and divider,
  MOVEM's mask). The results are the same: 4,709 ISA cases equal, bench
  c 32,258 clocks at latency 2.
- With `-DCC_PHCLK` the phase register has a clock pin of its own, so
  nextpnr reports the paths from it separately (`sh
  study/core/scripts/pnr_ce.sh`, the fabric clock at 85.13 MHz).

| seed | phase -> enable, ns (budget 11.75) | two-clock paths, ns (budget 23.5) |
| --- | --- | --- |
| 1 | 7.96 | 18.79 |
| 2 | 7.40 | 19.54 |
| 3 | 7.64 | 19.41 |
| 4 | 6.57 | 19.78 |

**Both close on every seed.** The phase path is 4 levels of logic and 6
ns of routing: synthesis folds the phase into the registers' set, reset
and enable terms, it does not stay a plain enable net. At 22x (6.41 ns)
it is 1.02 to 1.24 times the budget, well under what v2.2 ships at. The
two-clock paths are where they were on the divided clock (18.6 to 20.3
ns). The clock-enable build is 4,486 LUT4 in the wrapper, 5,194 logic
cells routed.

For the build, `check_timing.py` needs two classes for the core in place
of the kernel's four: core register -> core register or port, 2T; phase
register -> anything, 1T. The bench must assert what the 2T class
assumes, as it does today for the kernel: no core register changes at a
clock without `ce`, and no adapter output into the core changes in the
clock before one.

## 8. Size

Today's adapter, synthesized alone with the kernel as a black box
(`synth_ecp5 -abc9`, v2.2):

| | LUT4 | CCU2C | FF | EBR |
| --- | --- | --- | --- | --- |
| `tg68_bus.v`, v2.2 | 1,805 | 108 | 960 | 16 |
| the same with the three predictors off (`FPRED`, `EFETCH`, `DPRED` = 0) | 1,308 | 86 | 758 | 16 |
| and steps 17, 20, 26c, 30, 32 and 38's adapter parts off | 1,150 | 81 | 724 | 16 |

(v2.0's adapter was about 1,040. v2.2's speed work added about 750 LUT4
to the adapter, beside the 1,250 it added to the core.)

The new adapter, estimated from those:

| | LUT4 |
| --- | --- |
| the memory side without predictors or step extras (the 1,150 row) | 1,150 |
| less the step logic, the seven-way `k_dat` multiplexer, the long-ack terms | -150 to -250 |
| pairs at 2 mod 4, IC KEEP, the early SDRAM request (the difference between the two lower rows) | +160 |
| the fetch engine's miss machine, `f_need`, the redirect compare | +80 to +120 |
| accesses in two parts, assembling `d_rdata` | +80 to +150 |
| a second set of compares (both caches are looked up at once), sharing the port and the bus | +60 to +100 |
| the repeat-on-write rule | +30 to +60 |
| **sum** | **about 1,300 to 1,600** |

An estimate from a list, and phase 1 showed what those are worth: the
core's came out at and just over its upper end. The firm part is that the
predictors (500 LUT4, measured) go and nothing of that size comes back.

Core plus adapter:

| | LUT4 |
| --- | --- |
| TG68K v2.2 core + adapter | 9,560 + 1,805 = **11,365** |
| soft core as built (the subset) + new adapter | 4,200 to 4,700 + 1,300 to 1,600 = **5,500 to 6,300** |
| soft core, whole instruction set (the plan's phase 4 extrapolation) + new adapter | 5,000 to 5,600 + 1,300 to 1,600 = **6,300 to 7,200** |

So the swap returns about 4,200 to 5,100 LUT4 with the whole instruction
set, on top of today's 2,000 to 2,500 cells of headroom. Block RAM: 16
for the caches as today, plus 6 to 13 for the core's ROMs (21 are free).

## 9. What is not designed here

- The bus error path (`f_berr`, `d_berr`): the core has no exception
  but the illegal instruction yet.
- Interrupt sampling against a micro-op in flight, and STOP.
- The `tg68_bus.v` test benches' assertions. Many are about kernel
  steps (`cc_bad`, `fp_chk_bad`, `dp_chk_bad`, `iw_ra_bad`, the 2T
  checks on `k_din_*`). Each needs its counterpart or a reason why it is
  gone. That list is the first job of the session that builds the
  adapter.
- Chip RAM latencies are from TG68K's run and one estimate (the write's
  8 clocks), not from a bench.
