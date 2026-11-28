Base64 TG68: STEP 26b COLD-BOOT TEST, fast branches ON from power-on
(branch step26b-branch, build.py --kopt-on). Not a release.

The step26b_switch design with one difference: the fast-branch switch
starts ON at power-on (speed BRANCH OFF still turns it off). Two seeds of
the same netlist:

  step26b_kon_s4    seed 4: the most timing margin (1.13x / 1.42x / 1.56x
                    at 16x / 20x / 22x); SDRAM pins 4.27 / 1.60 ns (the
                    shortest path close to the 1.55 ns limit)
  step26b_kon_s17   seed 17: the most SDRAM hold margin (pins 4.11 /
                    1.94 ns); logic 1.23x / 1.54x / 1.70x: 22x is past
                    what has run on the board (1.66x), so test it at 12x
                    and 20x, and 22x only as an extra

Test: let the machine go cold (off 30+ minutes), then power on, several
times, with each. Does it boot every time? Then the usual quick checks,
and "speed" (BRANCH ON should be reported by "speed BRANCH ON").

This is seed 17.
