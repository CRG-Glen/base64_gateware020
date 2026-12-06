# Step 32: one clock off every SDRAM request

Status: **built, timing builds running** (4 December 2026). Branch
`step32-sdram-req`, from `step31-early-fetch`. Glen: "do one clock off
every sdram request then search for the best seed possible with that."

## Goal

The direct port's request reaches sdram_ctrl on the edge the adapter
makes it, not a clock later: a clock off every fast RAM read that misses
the caches, every posted write's start, and everything with the caches
off (WHDLoad games, EON).

## Background

- tg68_bus.v: `dp_req_i` is the decision (DECIDE, CCMP, DDATA, ...);
  `dp_req` was a plain copy a clock later ("so the register that feeds
  the SDRAM command logic can sit beside it").
- fastmem_zii.v: `saddr_r` loads the SDRAM address from the kernel's
  address every clock unless `dp_hold` (= `dp_busy`, set with the
  request); a prefetch's `dp_inc` makes it the next word.
- sdram_ctrl.v (step 14): `pre_open / pre_hit / pre_ras`, IDLE's open-row
  decision, are registered from that address a clock ahead; a sim-only
  check (`pre_bad`) fails on any stale use.
- backlog item 4 warned: those rely on the address being stable a clock
  before the request.

## The change (as built)

1. `REQ0` (`` `REQ0_DEFAULT `` 1): `dp_req = dp_req_i && ((!dp_bsy2 &&
   !dp_inc_r) || dp_req_q)`; `dp_req_q` is the old copy.
2. The early request is allowed only when saddr_r loaded the final
   address on the edge before the request: dp_busy (dp_hold) low two
   clocks before (`dp_bsy2`). The first version had no such gate:
   fastmem's pre_bad fired (bank 2) and the SDRAM model saw a WRITE to a
   bank not ACTIVE.
3. A prefetch whose dp_inc has just risen (`dp_inc_r`: saddr_r takes the
   next word on the request's edge) goes the old way too. In practice
   every prefetch follows a busy read and is already held back by
   dp_bsy2 (a mutant without this gate passes); kept, and asserted.
4. tb_top: the earliest answer is now 2 clocks (was 3; the adapter only
   must not see it in CCMP); the step 32 assertion: on every early
   request saddr_r is unchanged from the edge before, and the request
   edge is >= 3 clocks after the kernel moved.
5. check_timing.py: kernel -> saddr_r is class R (2T); saddr_r ->
   pre_open / pre_hit / pre_ras is a new class 'P' at 1T (the early
   request uses them one clock after saddr_r loads); saddr_r -> the
   command registers keeps its 2T (saddr_r does not change on the early
   request's edge: asserted).

## Log

- Sims (step 31 -> step 32): **coff 115,884 -> 105,708 (-8.8%)**, readoff
  11,316 -> 10,560 (-6.7%), copy 8,844 -> 8,580 (-3.0%), c 55,464 ->
  55,320 (-0.3%), op 18,096 -> 18,072, wrfast 6,672 -> 6,660; read,
  scatter, chip, wrchip, wrmix unchanged; at 20x c 33,468 / coff 69,840,
  at 22x c 30,516 / coff 63,708. Early requests: c 4,392, coff 12,994.
  isa 0 of 1,830 differ; bus, top, fastmem, PERF=0, CAL_TEST, sd PASS;
  `REQ0_DEFAULT=0` gives step 31's numbers.
- Mutants: no busy gate (pre_bad, SDRAM model violation): FAIL as it
  should; no prefetch gate: passes (redundant, see 3).
- **Build (seeds 1-8): 6 of 8 PASS.** Best: seed 4, +0.92 ns, 22x
  **1.671x** (step 31's tested 1.674x); others 1.687-1.780x. The two
  misses (seed 1 -0.16 ns icache tag -> fp_tq / ic_qt, seed 2 -0.62 ns
  DECIDE -> dp_fast) are older paths; the new ones pass with room: saddr_r
  -> pre_* 7.41 ns (1T), the early-fetch row 8.47 ns. Seed 4 kept in
  /home/user/b32_s1_8. Glen asked for the best seed possible: seeds 9-32.
- **Seeds 9-32: 24 of 24 PASS** (30 of 32 in all). Best: **seed 21,
  +1.23 ns, 1.180x / 1.475x / 1.623x** (16x / 20x / 22x); then 13 1.635x,
  14 1.637x, 27 1.640x. Test bitstream: seed 21, `bitstreams/step32_sdram_req/`.
- **Glen, hardware (seed 21, step32_sdram_req), 12x and 22x, 6 December
  2026.** Against step 31: caches on, AIBB MemTest 19.08 / 32.77 MB/s
  (+6.4 / +4.4%), xSysInfo fast RAM 25.61 / 43.39 MB/s (+7.7 / +7.5%),
  xSysInfo 21404 / 38933 (+0.8 / +0.6%), Frontier CPU 37.3 / 67.7 fps
  (+1.4 / +1.5%), Frontier 29.5 / 37.2, SysInfo 11946 / 21944 (same).
  **Caches off: SysInfo 5310 / 8766 (+9.1 / +8.0%)**, AIBB 8.69 / 15.15
  (+6.8 / +11.7%), xSysInfo 9561 / 17588 (+0.9 / +2.5%), fast RAM 23.10
  / 38.78 MB/s (+8.5 / +7.6%). SD 2.0 / 3.0.
- **At 22x the LED went pink/white again** (the 7 MHz aligner slipped):
  `speed` $F716, both samples moved, one automatic swap: the same as step
  27's seed 11. Steps 30 and 31 (seeds 1 and build 2 seed 8) stayed
  clean. This step does not touch the 7 MHz capture; it looks build-
  dependent (where the clock network puts the sample). Next:
  `later-7m-capture.md` (proposed to Glen).
