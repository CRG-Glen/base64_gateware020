# Step 1: the framework every test runs in

## Goal

One program, `build/vmark`, that detects the machine, takes over the
display, runs a list of tests chosen on the command line, times each in
frames per second with uncapped triple buffering, restores the system and
writes the results. Two trivial tests prove the timing. Everything after
this step is "write a test, register it".

## Background

- Step 0 left: `src/os/crt0.s` (Shell + Workbench start), `lvo.txt` ->
  `build/gen/osstubs.*`, `rt.c` (dos/graphics, `put`, `fmt_*`,
  `file_write`), `sys.c` (`sys_takeover`, `sys_restore`, beam waits),
  `hw.h` (register offsets), `src/hello/chiptest.c` (a hand-built copper
  list, blitter fills).
- chiptest counts frames by polling the beam. That is fine for a smoke test
  and wrong for a benchmark (a long blit hides a whole frame). Step 1 uses
  a vertical-blank interrupt server instead.
- Offsets used below are the documented AmigaOS structures: ExecBase
  `AttnFlags` (UWORD) at 296, `LibNode.lib_Version` (UWORD) at 20;
  GfxBase `DisplayFlags` (UWORD) at 206 (PAL = 4, NTSC = 1); custom
  `VPOSR` bits 14..8 = Agnus/Alice ID, `DENISEID` at 0x07C.

## The change, in order

1. **CPU check in crt0 (68000 code).** Before `jsr main`: if
   `AttnFlags & AFF_68020` (bit 1) is clear, open dos.library, write
   "VectorMark needs a 68020 or better." to `Output()` (if any), close it
   and return 20. Also refuse exec version < 37 the same way ("needs
   Kickstart 2.04"). Use `move.w`/`btst`, nothing 020-only. Test: a
   vamos run with `-C 68000` must print the message and exit 20
   (`tools/run_tests.sh`).
2. **`src/os/machine.c/.h`:** fill a `struct Machine` once: CPU (68020/
   030/040/060 from AttnFlags), FPU present, chipset (OCS / ECS / AGA from
   GfxBase `ChipRevBits0` (UBYTE at 236): bit 2 = AGA Alice, bit 0 = ECS
   Agnus, bit 1 = ECS Denise; cross-check with the Agnus/Alice ID in
   `(VPOSR >> 8) & 0x7F`: 0x00/0x10 OCS, 0x20/0x30 ECS, 0x22/0x23/0x32/0x33
   AGA, and log both in the results file),
   PAL/NTSC (GfxBase DisplayFlags; the Agnus ID bit 0x10 as a cross
   check), Kickstart version.revision, chip and fast RAM free
   (`AvailMem`). `machine_text()` formats it for the results file.
3. **Frame timer, `src/os/vbl.s` + `vbl.h`:** a VERTB interrupt server
   (struct Interrupt built in C: node type NT_INTERRUPT = 2, priority 10,
   name, `is_Data` = &vbl_state, `is_Code` = the asm routine), added with
   `AddIntServer(5, ...)` in `sys_takeover`, removed in `sys_restore`.
   The routine: increment `vbl_count`; if a finished buffer is queued,
   write its copper list address to `COP1LC` and mark the previously
   shown buffer free; `moveq #0,d0`; `rts` (Z set: the chain goes on).
   Interrupts stay enabled throughout (the OS keeps running); task
   switching is off (Forbid) during a test.
4. **Display, `src/gfx/display.c/.h`:** `display_open(mode)` allocates
   three buffers in chip RAM (`AllocMem(MEMF_CHIP|MEMF_CLEAR)`, AGA:
   8-byte aligned) and one copper list per buffer. Modes:
   ECS: 320x256 (NTSC 320x200), 5 bitplanes, 32 colours (12-bit);
   AGA: 320x256/200, 8 bitplanes, FMODE = 3, palette in 24 bits via
   BPLCON3 LOCT. Bitplanes non-interleaved for now (the rasterisers in
   step 3 may ask for interleaved; keep the stride in the struct).
   `display_back()` returns the buffer to draw in (waits only if both
   other buffers are queued/shown), `display_swap()` queues it for the
   next VBL. `display_set_palette(rgb24[], n)`.
5. **Test runner, `src/core/runner.c/.h`:**
   `struct Test { const char *id, *name; UWORD flags; int (*init)(void);
   void (*frame)(ULONG n); void (*done)(void); }` with flag `T_AGA_ONLY`.
   `run_test(t, seconds)`: init; wait a VBL; record `vbl_count`; call
   `frame(n)` + `display_swap()` until `seconds * vbl_rate` VBLs have
   passed; record frames and VBLs; done. Result: frames, VBLs, fps x 100
   (integer: `frames * rate * 100 / vbls`).
6. **Two tests, `src/tests/basic.c`:**
   `clear_blit` (the blitter clears the back buffer, all planes, then the
   CPU writes the frame number in a corner with blitter-free code) and
   `clear_cpu` (the CPU clears with `move.l` x 8 unrolled, in asm or in C
   checked with `objdump`). Both show visibly changing frames so a frozen
   display is obvious.
7. **`src/vmark.c` main:** parse the command line (`__cmdline`): test
   ids to run (default all), `-s N` seconds per test (default 10),
   `-ecs` / `-aga` to force the mode (default: AGA if present), `-o FILE`
   results file (default `vmresult.txt`), `-ready` writes `vmtest.ready`
   when the first test's picture is up (harness only). Results file:
   ```
   VectorMark <version>
   machine cpu 68030 fpu 0 chipset AGA video PAL kick 47.115 chip 1843200 fast 16777216
   mode aga
   test clear_blit frames 812 vbls 500 fps 81.20
   test clear_cpu  frames 655 vbls 500 fps 65.50
   ```
   Also print the same to the Shell.
8. Makefile: `vmark` from `src/os`, `src/gfx`, `src/core`, `src/tests`.
   Keep `chiptest` and `cputest` building.

## Tests

- `run_tests.sh`: the vamos 68000 refusal (item 1); `vmark -s 2 -ready`
  in FS-UAE on `ecs` and `aga` must write a results file with both tests,
  fps > 0, `chipset ECS`/`AGA` respectively, `mode ecs`/`aga`; the
  screenshot shows the test picture (check it by eye once and say so in
  the log; then add a coarse automated check: the PNG is not a single
  colour).
- Mutants (break on purpose, see the test fail, restore): the VBL server
  not counting (runner must time out with an error instead of hanging:
  give `run_test` a frame-count safety limit); the chipset detection
  forced to OCS on the AGA config; the CPU check inverted.

## Numbers

None from step 0 can move. The emulator's fps are meaningless; Glen's
board gives the first baseline.

## Acceptance

1. `sh tools/run_tests.sh` passes (all of the above).
2. On Glen's A500+ (ECS): `vmark` from the Shell runs both tests, the
   picture is stable (no tearing, no flicker), the Workbench screen comes
   back, the results file is right (machine line correct, fps plausible
   and repeatable within 1% between two runs). Same from Workbench via
   "Show All Files".
3. `vmark -ecs` on an AGA config in the emulator runs in ECS mode.

## Fallbacks

- If the VERTB server misbehaves on Kickstart 3.2 in the emulator, try
  the server on INTB_COPER (copper interrupt at a fixed line) before
  anything else, and say which in the log.
- If triple buffering shows a torn frame on hardware, swap only inside
  the interrupt and never from the main loop (that is the plan already:
  check the code does it).

## Stop and report to Glen

- If the A500+ hangs or does not return to Workbench (the takeover order
  in `sys.c` may need changing: that touches the OS, ask).
- If two hardware runs differ by more than 1%.

## Log

(builder: record test results, screenshots checked, Glen's numbers here)
