Base64 TG68: STEP 35a TEST, quarter-phase 7 MHz samples (monitor only).
Branch step35-quarter (on step34-decide), build.py --kopt-on, the
patched nextpnr. Not a release.

step34_decide + a second clock, the system clock a quarter period later
(spare PLL outputs; at 12x it is the system clock itself), and two more
7 MHz samples on it. With the rising / falling pair that makes four
sample points a quarter period apart at 16x, 20x and 22x. They are only
WATCHED: the 7 MHz capture still uses the rising or falling sample as in
step 32 / 34. The point is to see, on your board, where the four points
sit and which of them move, before the calibration is taught to use them
(step 35b). The CPU is the same as step 34 (every simulation identical).

Seed 32 of 32 (26 of 32 pass at 12x, pins included): worst 1T +0.89 ns;
1.22x / 1.52x / 1.68x at 16x / 20x / 22x. 1.676x at 22x is right at the
most your board has run (1.674x); the extra clock made this design's 22x
margin worse than step 34's (1.64x), so 22x may be marginal on this one.

speed 1.8 (in this folder) prints, after the usual lines:
  the quarter-phase sample has moved since the calibration     (if so)
  the inverted quarter-phase sample has moved ...               (if so)
  7 MHz edge seen, clocks after the falling sample: rising 1, quarter 1, inverted quarter 0
  Register:     $170C, $8100
The "clocks after" numbers show where each sample catches the 7 MHz edge
against the falling one (0 or 1 normally).

Test: at each speed, 12x, 16x, 20x and 22x: switch, run `speed` straight
away, then the usual benchmarks (at 22x the Frontier CPU timedemo), then
`speed` again; note all the lines and both register values. If 22x
crashes, the readings taken straight after switching to it are still the
useful part.
