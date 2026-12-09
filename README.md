# Base64 020: 68020 gateware for jbilander's Base64

A **68020** for the Amiga 500, on jbilander's
[Base64](https://github.com/jbilander/Base64) accelerator. Tobias Gubener's
**TG68K.C** core (in m1nl's fork with a 32-bit data path) runs in 68020
mode on the board's iCESugar-Pro (Lattice ECP5), built entirely with the
**open-source** FPGA tools. It keeps everything the original gateware
offers: fast RAM, SD card boot, autoconfig and MapROM, and adds caches and
a clock you can change while the Amiga runs.

**The design, the build and the test benches are in [`tg68/`](tg68/README.md).**

> **If you use this build, read the
> [original project's README](https://github.com/jbilander/base64_gateware#readme)
> as well.** It covers the Base64 hardware, the iCESugar-Pro module and
> programming it.

| | |
| --- | --- |
| CPU | TG68K.C, 68020 mode, 32-bit reads and writes at any even address (caches and fast RAM), taken short branches in 2 steps, barrel shifter (any shift in one step), a second address adder (lea / pea / jsr / jmp and indexed modes a step shorter), divide three bits a step (divs.w in 9 steps) |
| Clock | **12x, 16x, 20x or 22x** the Amiga's 7.09 MHz (85.1, 113.5, 141.9, 156.1 MHz), switched at run time with the `speed` command; power-on 12x. No board mod |
| Caches | 8 KB instruction (fast RAM, Kickstart and Chip RAM code) + 8 KB data (fast RAM and Kickstart), write-through; sequential fetches, jump targets and data reads predicted (cache hits in 4 clocks); a CPU write drops only its own cached code |
| Fast RAM | up to 8 MB Zorro II + 16 MB at `$08000000`, direct SDRAM path |
| Also | 8-entry Chip RAM write buffer, SD card boot (sfsd.device), MapROM (Kickstart in SDRAM), autoconfig |
| Not included | MMU, FPU |

Measured on an A500+ (Kickstart 3.x), v2.2, caches on / off:

| | 12x | 16x | 20x | 22x |
| --- | --- | --- | --- | --- |
| SysInfo Dhrystones | 12608 / 5339 | 16832 / 6515 | 21048 / 7560 | **23156 / 8071** (24.17 MIPS) |
| AIBB MemTest | 19.08 / 8.89 MB/s | 23.92 / 11.05 MB/s | 29.82 / 13.79 MB/s | **32.76 / 14.76 MB/s** |
| xSysInfo Dhrystones | 22118 / 10721 | 29768 / 12702 | 36868 / 16647 | **40557 / 18074** |
| xSysInfo fast RAM | 26.51 / 23.86 MB/s | 32.75 / 29.38 MB/s | 41.00 / 36.61 MB/s | **44.95 / 39.97 MB/s** |
| SD card (xSysInfo) | 2.0 MB/s | 2.2 MB/s | 2.7 MB/s | 3.0 MB/s |
| Frontier timedemo (average fps) | 30.5 | 34.4 | 37.0 | 37.8 |
| Frontier CPU timedemo (average fps) | 39.5 | 52.2 | 65.3 | 71.5 |

Against v2.1 (caches on): SysInfo +9.4%, AIBB MemTest +13%, xSysInfo
+18%, fast RAM +11%, the Frontier CPU timedemo +16.5% at every speed.

Games that keep their code in Chip RAM (Frontier, Gloom) run from the
instruction cache, and their screen writes go through the write buffer
while the CPU carries on. Kickstart runs from fast RAM via MapROM. Chip
RAM itself is the Amiga's own 7 MHz bus and does not get faster with the
clock, which is why the Frontier timedemo gains less from 20x and 22x than
the benchmarks do; its CPU timedemo shows the CPU itself.

## Getting it running

1. Download the newest release from the
   [Releases](https://github.com/CRG-Glen/base64_gateware020/releases)
   page and unzip it. It has two bitstreams (the same design, packed two
   ways: `_fast` loads faster at power-on, `_plain` is the fallback if a
   board will not load `_fast`), the `speed` and `maprom` commands, and a
   `ReadMe.txt`.
2. **With the module out of the Amiga** (see the warning below), plug it
   into your PC by USB-C and copy the `.bit` file onto the iCELink drive it
   shows up as. Wait a few seconds while it writes the flash. If a
   bitstream that should work does nothing (LEDs lit, no boot), copy it
   again: an incomplete copy can look like that.
3. Fit the module and boot. It starts at 12x. ShowConfig should list the
   Base64 boards, and SysInfo reports a 68020.
4. Copy `speed` and `maprom` to `C:` (or anywhere in your path).

> ### Program the module OUT of the Amiga
>
> Nothing on the module protects its 5V rail from USB 5V. If you plug in
> USB while the module is fitted, the Amiga's 5V and your PC's 5V are tied
> together directly, and whichever is higher back-drives the other (usually
> your PC ends up powering the Amiga). Program the module before seating it
> in the socket.
>
> If USB must stay connected while the module is fitted, use a **data-only
> cable** with the 5V wire cut, keeping D+, D- and GND.

## The `speed` command

```
speed             show the clock in force, and whether the 7 MHz timing slipped
speed 12          85.1 MHz, the board's own clock (power-on default)
speed 16          113.5 MHz
speed 20          141.9 MHz
speed 22          156.1 MHz
```

- The switch happens at once, while the Amiga runs: the board waits for the
  buses to go idle, changes the clock, recalibrates how it samples the
  Amiga's 7 MHz clock (about 9 ms) and carries on.
- The speed **stays over a reset**. Switching the Amiga off and on always
  returns to 12x, so a speed that is too fast for a board is undone by a
  power cycle.
- To start at 22x (or 20x) every time, add `speed 22` near the top of
  `S:Startup-Sequence` (or to `S:User-Startup`).
- `speed` with no argument shows the clock, the speeds the board offers
  and whether the 7 MHz timing has slipped since the last speed change
  ("7 MHz timing: OK"). A slip (the red LED too) means the board lost the
  Amiga's 7 MHz phase for a moment; v2.2 rides out the noise on the
  Amiga's 7 MHz clock that caused the occasional slip at 22x before.
- 16x, 20x and 22x run the FPGA past its worst-case timing model (20x:
  about 1.5x, 22x: about 1.64x). They run on the developer's A500+,
  including hours at 20x and long Frontier CPU timedemo runs at 22x, but
  every board is different: if one is unstable, use a lower speed. 22x also runs the SDRAM close to its 166 MHz rating.
- The ICS570B clock chip must be strapped for x12 (stock).

## The `maprom` command

The board's boot ROM copies Kickstart into SDRAM and runs it from there
(MapROM) at every boot, so ROM code runs at fast RAM speed and is cached.
`maprom` is for checking it and comparing:

```
maprom            copy Kickstart into SDRAM and switch over
maprom OFF        switch back to the motherboard ROM
maprom STATUS     report only
```

`maprom STATUS` normally reports "active". MapROM always clears on a reset,
and the boot ROM sets it again.

## Status

v2.2 runs on the developer's A500+ at 12x, 16x, 20x and 22x. The design
notes in [`tg68/README.md`](tg68/README.md) describe every step of the
speed-up work, and [`tg68/docs/HISTORY.md`](tg68/docs/HISTORY.md) has the
measurements. The step-by-step branches and their test bitstreams were
removed after v2.2: the code is on `main` (each release squash-merged),
the published bitstreams are on the Releases page, and the plans and
history keep what every step did and measured.
[`tg68/CLAUDE.md`](tg68/CLAUDE.md) and [`tg68/plans/`](tg68/plans/README.md)
hold the working rules and plans.

## Credits and licences

- **CRG-Glen**: this 68020 gateware project, its testing on real
  hardware, and the direction of the work.
- **Claude** (Anthropic's AI model, through Claude Code): design and
  implementation of the speed-up steps, the simulation benches and the
  timing method, working with Glen.
- **Tobias Gubener** (TobiFlex): the TG68K.C core (LGPL-3.0).
- **m1nl**: the TG68K.C fork with the 32-bit data path (LGPL-3.0), and the
  IcePi Zero Minimig that showed how fast this core can go.
- **jbilander**: the Base64 hardware (CC BY-SA 4.0) and the fx68k gateware
  this build is derived from.
- **Alastair M. Robinson**: the original Base64 gateware and its TG68 work.
- **Niklas Ekström**: the SD controller (GPL-2.0-only) and sfsd.device.

The parts keep their own licences. The base64_gateware sources carry no
licence file, so the terms for the parts derived from them are still to be
agreed with their author.

This repository started as a fork of
[jbilander/base64_gateware](https://github.com/jbilander/base64_gateware).
From v2.0 it holds only the 68020 build (`tg68/`): the original gateware
and jbilander's fx68k build are in that repository.
