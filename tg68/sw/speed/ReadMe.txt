speed 2.1 -- Base64 TG68 system clock (v2.2 gateware; also v2.0 / v2.1)

  speed             show the clock in force
  speed 12          85.1 MHz, the board's own clock (power-on default)
  speed 16         113.5 MHz
  speed 20         141.9 MHz
  speed 22         156.1 MHz (offered only when the gateware reports its
                   22x PLL locked)
  speed 20 RISE     the same, 7 MHz sampled on the rising clock edge
  speed 20 FALL     ... or on the falling edge (normally calibrated)

The change happens at once, while running: the gateware waits for the
buses to go idle, switches, recalibrates its 7 MHz capture (~9 ms) and
carries on. Asking for the speed already in force just recalibrates.
The speed stays over a reset; switching the Amiga off and on returns to
12. So if a speed is too fast for a board, a power cycle undoes it.

To start at a higher speed every time, put "speed 22" (or 20, 16) near
the top of S:Startup-Sequence, or in S:User-Startup.

"speed" reports the clock in force, the speeds the gateware offers, and
whether the 7 MHz timing has slipped since the last speed change:

  System clock: 22x 156.1 MHz
  Available:     12 16 20 22
  7 MHz timing: OK (no slip since the last speed change)

"SLIPPED" there (the red LED shows it too) means the board lost the
Amiga's 7 MHz phase for a moment; the Amiga normally carries on. If it
happens often at a speed, use a lower one.

16x, 20x and 22x run the FPGA past its worst-case timing model (20x:
about 1.5x, 22x: about 1.62x). They run on the developer's A500+, but
every board is different: if one is unstable, use a lower speed.

Needs the ICS570B clock chip strapped for 12x (stock). With gateware
older than v2.0 (14x) it reports the wrong speeds; use the speed command
that came with that gateware.
