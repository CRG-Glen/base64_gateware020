# Step 35: four 7 MHz sample points (a quarter-phase clock)

Status: **35a run on hardware; 35b on hold (the plan's premise did not hold)** (7 December 2026). Glen: "Four sample points" (after
step 33's DELAYF failed on hardware). Branch `step35-quarter`, from
`step34-decide` (which runs at 22x on Glen's board).

## Goal

At 16x, 20x and 22x the 7 MHz capture can choose among four sample
points a quarter period apart instead of two half a period apart, so a
build whose two samples both sit near the 7 MHz transition (the 22x slips
on steps 27 and 32) always has a clean point. At 12x (no PLL) the two
samples stay as they are.

## Background

- Today: `s_7m_fall` (negedge `clk`) and `s_7m_rise` (posedge `clk`),
  each through a 2-flop synchroniser (`s_7m`, `s_7m_r`), edge detects
  `edge_7m_f` / `edge_7m_r`; the calibration (`jit_f` / `jit_r`, `smp_r`)
  picks one, `swap_req` swaps on drift. Where the samples sit against the
  7M edge depends on the PLL phase and the clock mux / network: it
  differs per build and per speed, and drifts with temperature.
- Step 33's DELAYF was the other way to move the point: Trellis cannot
  drive its MOVE / DIRECTION, and the build with it crashed at 22x.
- Clocks (clkgen.v): PLL A (VCO 567.5 MHz) CLKOP /4 = 20x (`c14`), CLKOS
  /5 = 16x (`c16`); PLL B (VCO 624.3 MHz) CLKOP /4 = 22x (`c22`); 12x is
  the pin. A fabric glitch-free mux and a DCCA make `clk`. Free: PLL A
  CLKOS2 / CLKOS3, PLL B CLKOS / CLKOS2 / CLKOS3.

## The change, in two parts

### 35a: quarter-phase samples, monitor only (hardware data first)

1. **clkgen**: a second clock `clkq`, the same frequency as `clk` and a
   quarter period later: PLL A CLKOS2 /4 with CPHASE +1 VCO cycle (20x),
   CLKOS3 /5 with CPHASE +1, FPHASE 2 (1.25 VCO cycles, 16x), PLL B CLKOS
   /4 CPHASE +1 (22x); at 12x `c12` itself (the two extra samples then
   duplicate the existing ones). A second glitch-free mux on the same
   `sel`, a second DCCA. In the sims: the PLL model's outputs delayed a
   quarter period.
2. **top**: `s_7m_q` (posedge `clkq`) and `s_7m_qn` (negedge `clkq`) from
   `clk_7m`, each into a 2-flop synchroniser on `clk` (an asynchronous
   crossing, like the pin itself), edge detects, and the same movement
   counting as `jit_f` / `jit_r` (`jit_q`, `jit_qn`, sticky `cal_jq`,
   `cal_jqn`, `fr_q`, `fr_qn`).
3. **report**: +$F00C bits 9 / 10 = the quarter samples moved since the
   calibration; bits 11-15: `fr_q - fr_f` (where the quarter sample sees
   the edge against the falling one, mod the period count) so Glen's
   readings show the four points' spacing. `speed` 1.8 prints them.
   The capture itself is unchanged: the aligner still uses `smp_r`.
4. check_timing: the `clkq`-domain samplers are an asynchronous start
   (no budget; class reason in a comment); tb asserts they only feed the
   synchronisers.
5. Hardware (Glen): `speed` at each speed after a long run: which of the
   four points moved, and the spacing. Expected: at 16x-22x the quarter
   samples sit between the two existing ones.

### 35b: the calibration chooses among four (after 35a's data)

The aligner's `edge_7m` from a 4-way select (`smp_sel`), the window
counting all four, the choice = the quietest point (ties: the one
furthest from a moving one), `swap_req` moving to the next quiet point;
RISE / FALL forcing kept. Designed from 35a's hardware readings.

## Tests (35a)

- bus, top, fastmem, every bench: identical clock counts (monitor only).
- CAL_TEST / CAL_DRIFT: the existing expectations unchanged; new: the
  quarter samples' movement flags and spacing as the tb's clock model
  says (the tb knows where each point sits against its 7M model).
- Mutants: the quarter clock's phase not shifted (spacing reads 0), a
  synchroniser stage removed (the tb assertion fires).

## Numbers that must not move

Every bench's clock and step counts (step 34's = step 32's).

## Acceptance (35a)

Sims pass; timing passes at 12x with the 22x ratio near step 34's
(1.64x); `clkq` placed on a global; Glen's readings at 16x / 20x / 22x
show four distinct points.

## Fallbacks and stop conditions

- If nextpnr cannot route a second muxed clock onto a global, or the
  build's 22x margin drops by more than ~0.03x: stop and report.
- If the hardware shows the quarter samples equal to the existing ones
  (no spacing): the PLL phase parameters do not do what the plan says;
  report with the readings.
- 12x keeps two points; if 12x ever slips, that is a separate step.

## Log

(the builder writes here)
- 35a as planned (commits 75f72e2, 95f89c3). clkq on its own global
  (nextpnr: clk global 8, clkq global 9; DCCA 2 of 56).
- Sims against step 32/34: bus, top, fastmem, isa, every bench
  **identical**. CAL_TEST / CAL_DRIFT PASS; in CAL_DRIFT at 16x-22x the
  rising sample moves after the drift while the quarter samples stay
  clean. tb: clkq a quarter period after clk at 16x / 20x / 22x and with
  it at 12x (646,068 edges checked), the quarter samplers change only on
  clkq edges, and at 12x repeat rise / fall. Mutant: the 16x quarter
  clock taken from 20x's (c14q): caught (1.762 ns, want 2.202).
- speed 1.8: the quarter flags, the four points' edge positions, +$F00C.
- **Build: 26 of 32 PASS, best 22x 1.676x** (seed 32; 10 1.677x, 16
  1.684x); step 34 alone 8 of 8 / 1.638x, 33b on 34 32 of 32 / 1.613x.
  The failing paths are step 34's remaining heads (CCMP's tag compare
  `cc_want_k` -> 9 cells -> `k_clkena_lw2_n` / `q`; the early-fetch tag
  compare -> `dp_fast`): synthesis churn again, not the new logic. Stop
  condition (> 0.03x): reported to Glen. Seed 32 packaged for the data
  (`bitstreams/step35a_quarter/`), 22x flagged as marginal.
- **Glen, hardware (seed 32, step35a_quarter), 7 December 2026.**
  +$F00C decoded (edge position vs the falling sample, clocks; 3 = -1):

  | speed | +$F00A / +$F00C | moved | fall / q / rise / qn |
  | --- | --- | --- | --- |
  | 12x | $170C / $1900 | none | 0 / -1 / 0 / 0 |
  | 16x | $3710 / $8900 | fall | 0 / 1 / 1 / 0 |
  | 20x | $3714 / $6700 | fall, q, qn (rise in use clean) | 0 / 0 / 0 / -1 |
  | 22x, switched | $0716 / $8B01 | q; one swap | 0 / 1 / 1 / 0 |
  | 22x, Frontier CPU x5 | $7716 / $8F01 | **all four**, no slip | 0 / 1 / 1 / 0 |

  The quarter clock works on hardware (at 16x and 22x the quarter
  samples sit between fall and rise as planned; at 12x clkq's own mux /
  DCCA puts it a clock early). It ran the Frontier CPU timedemo 5 times
  at 22x (1.676x).
- Reading: over a long 22x run **every one of the four points moved at
  some time**, the one in use included, with no slip. The points are a
  quarter period (1.6 ns) apart, so either the 7M edge wanders by more
  than that, or rare noise on the 7M line touches every point now and
  then. The flags are sticky (one move sets them), so they cannot tell
  which. exp_22x_7m (PLLs from 7 MHz) also showed both samples moved at
  22x: not the 12x clock path. A fixed choice among four (35b as
  planned) would not stop that. Proposed to Glen: report the per-point
  move counts (jit_f / jit_r / jit_q / jit_qn already count, saturating
  at 255, from the calibration on) to tell noise from drift; then either
  a vote across the four samples / more slip tolerance (noise) or moving
  ahead of the drift (drift).
- **Glen: "Measure the counts".** +$F010-$F018 (turbomem_zii decodes A4,
  not in TG68_PERF builds): moves since the calibration per sample (16
  bits, saturating: falling, rising, quarter, inverted quarter) and the 7M
  edges since / 65536; cleared with the calibration and on a swap. speed
  1.9 prints them. tb (PERF=0): power-on +$F010 0 clean, 6995 under
  CAL_TEST; mutant (+$F010 = the rising count) caught. Sims as before
  (fastmem's program does two more reads: 18 more bus cycles).
- Build with the counts: **1 of 8 seeds** (seed 6, 1.746x): the weak
  adapter paths again. `QUARTER_DEFAULT=0` added (no quarter clock; the
  counts for rise / fall still answer noise vs drift). Running: seeds
  9-24 of the full build, seeds 1-8 of the slim one.
- Results: full build (counts + quarter clock) **9 of 24 PASS**, best
  1.745x (seed 17), 1.748x (22); slim (`QUARTER_DEFAULT=0`, counts only)
  **2 of 8**, best 1.780x. Neither is safe for a 22x measurement (proven
  1.674x). Even a small counter block breaks the adapter's deepest 1T
  paths on most seeds: the CCMP tag compare (`cc_want_k` -> ~9 cells ->
  `k_clkena_lw2_n` / `q` / `bus_berr` / `cnt`) and the early-fetch tag
  compare (`ef_t` -> ... -> `dp_fast`). Step 34 took the register terms
  off the head; the two compares are what is left there.
- Proposed to Glen: fix those first (a "late select": the decision
  computed for hit and for miss in parallel, the compare choosing in the
  last level), then redo the measurement on top.

