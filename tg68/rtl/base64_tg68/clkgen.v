// v2.0: the second PLL makes 20x (141.88 MHz, x5/3: CLKI_DIV 3, CLKFB_DIV 5,
// CLKOP_DIV 4, VCO 567.5 MHz) in place of 14x (steps 13-15b). The names
// below still say 14 (c14, lock14, u_pll14, speed code 1): they are the
// names of the tested 20x build (renaming them would move the placement),
// so in this file "14" means 20x.
//
// TG68 step 13: the system clock, switchable between 12x, 14x and 16x the
// Amiga's 7.09 MHz while running.
//
//   12x  85.13 MHz   the ICS570B's clock, straight from the pin (no PLL: at
//                    power-on and after any reset the board runs exactly as
//                    before this step)
//   14x  99.32 MHz   PLL, x7/6  (CLKI_DIV 6, CLKFB_DIV 7, CLKOP_DIV 7, VCO 695)
//   16x 113.51 MHz   PLL, x4/3  (CLKI_DIV 9, CLKFB_DIV 12, CLKOP_DIV 6, VCO 681)
//
// The ratios are exact, so every clock has a whole number of cycles per 7M
// period and the bus bridge's 7M aligner re-locks to it (the switch
// sequencer in the top level clears ph_locked after a switch).
//
// The switch is a glitch-free clock multiplexer in fabric, then a DCCA onto
// the global network. Each source has an enable that changes only on that
// source's falling edge (two-flop synchroniser), and a source is enabled
// only once every other source's enable is seen off: the old clock stops
// low, then the new one starts from low, so no pulse is ever cut short.
// The design simply sees a pause of a few clocks. `sel` comes from the
// system clock domain and only changes while the switch sequencer holds the
// CPU and the buses idle; `cur` reports the source actually running.
//
// ENABLE=0 (the 16x board-mod build, TG68_X16): no PLLs, clk = clk_in.
`default_nettype none
module clkgen #(
    parameter integer ENABLE = 1,
    parameter integer QUARTER = 1   // step 35: 0 = no quarter-phase clock (clkq = clk)
)(
    input  wire       clk_in,     // 12x from the ICS570B (pin L1)
`ifdef TG68_PLL7M
    // exp-22x, build.py --pll7m: both PLLs take the Amiga's 7.09 MHz (pin
    // C7; below the PLL's rated 8 MHz input) instead of the 12x pin, as the
    // exp-7m-pll experiment did: A x80 (20x /4, 16x /5), B x88 (22x /4)
    input  wire       clk_7m,
`endif
    input  wire [1:0] sel,        // 0 12x, 1 20x (named 14 since step 13), 2 16x, 3 22x
    output wire       clk,        // the system clock
    output wire       clkq,       // step 35: clk a quarter period later (12x: = clk)
    output wire       lock14,     // PLL A (20x and 16x)
    output wire       lock16,     // = lock14 since exp-22x (16x is PLL A's CLKOS)
    output wire       lock22,     // PLL B (22x, exp-22x)
    output wire [1:0] cur         // the source running now (0 1 2 3)
);
generate if (ENABLE == 0) begin : g_fixed
    assign clk = clk_in;
    assign clkq = clk_in;
    assign lock14 = 1'b0;
    assign lock16 = 1'b0;
    assign lock22 = 1'b0;
    assign cur = 2'd0;
end else begin : g_pll
    wire c12 = clk_in;
    wire c14, c16, c22;
    wire c14q, c16q, c22q;   // step 35: the same, a quarter period later
`ifdef YOSYS
    // exp-22x: PLL A (VCO 567.5 MHz) makes 20x on CLKOP (/4, its feedback)
    // and 16x on CLKOS (/5); PLL B (VCO 624.3 MHz) makes 22x (85.13 x 11/6)
`ifdef TG68_PLL7M
    wire pll_in = clk_7m;
    localparam integer A_IDIV = 1, A_FDIV = 20, B_IDIV = 1, B_FDIV = 22;
    (* FREQUENCY_PIN_CLKI="7.094" *)
`else
    wire pll_in = c12;
    localparam integer A_IDIV = 3, A_FDIV = 5, B_IDIV = 6, B_FDIV = 11;
    (* FREQUENCY_PIN_CLKI="85.13" *)
`endif
    (* FREQUENCY_PIN_CLKOP="141.88" *)
    (* FREQUENCY_PIN_CLKOS="113.507" *)
    (* ICP_CURRENT="12" *) (* LPF_RESISTOR="8" *) (* MFG_ENABLE_FILTEROPAMP="1" *) (* MFG_GMCREF_SEL="2" *)
    EHXPLLL #(
        .PLLRST_ENA("DISABLED"), .INTFB_WAKE("DISABLED"), .STDBY_ENABLE("DISABLED"),
        .DPHASE_SOURCE("DISABLED"), .OUTDIVIDER_MUXA("DIVA"), .OUTDIVIDER_MUXB("DIVB"),
        .OUTDIVIDER_MUXC("DIVC"), .OUTDIVIDER_MUXD("DIVD"),
        .CLKI_DIV(A_IDIV), .CLKOP_ENABLE("ENABLED"), .CLKOP_DIV(4),
        .CLKOP_CPHASE(3), .CLKOP_FPHASE(0), .FEEDBK_PATH("CLKOP"), .CLKFB_DIV(A_FDIV),
        .CLKOS_ENABLE("ENABLED"), .CLKOS_DIV(5), .CLKOS_CPHASE(4), .CLKOS_FPHASE(0),
        // step 35: CLKOS2 = 20x a quarter period later (CLKOP's divider,
        // CPHASE + 1 VCO cycle = 1/4 of 4); CLKOS3 = 16x a quarter period
        // later (CLKOS's divider, + 1.25 VCO cycles: CPHASE + 1, FPHASE 2/8)
        .CLKOS2_ENABLE("ENABLED"), .CLKOS2_DIV(4), .CLKOS2_CPHASE(4), .CLKOS2_FPHASE(0),
        .CLKOS3_ENABLE("ENABLED"), .CLKOS3_DIV(5), .CLKOS3_CPHASE(5), .CLKOS3_FPHASE(2)
    ) u_pll14 (
        .RST(1'b0), .STDBY(1'b0), .CLKI(pll_in), .CLKOP(c14), .CLKOS(c16), .CLKFB(c14), .CLKINTFB(),
        .CLKOS2(c14q), .CLKOS3(c16q),
        .PHASESEL0(1'b0), .PHASESEL1(1'b0), .PHASEDIR(1'b1), .PHASESTEP(1'b1),
        .PHASELOADREG(1'b1), .PLLWAKESYNC(1'b0), .ENCLKOP(1'b0), .LOCK(lock14)
    );
`ifdef TG68_PLL7M
    (* FREQUENCY_PIN_CLKI="7.094" *)
`else
    (* FREQUENCY_PIN_CLKI="85.13" *)
`endif
    (* FREQUENCY_PIN_CLKOP="156.07" *)
    (* ICP_CURRENT="12" *) (* LPF_RESISTOR="8" *) (* MFG_ENABLE_FILTEROPAMP="1" *) (* MFG_GMCREF_SEL="2" *)
    EHXPLLL #(
        .PLLRST_ENA("DISABLED"), .INTFB_WAKE("DISABLED"), .STDBY_ENABLE("DISABLED"),
        .DPHASE_SOURCE("DISABLED"), .OUTDIVIDER_MUXA("DIVA"), .OUTDIVIDER_MUXB("DIVB"),
        .OUTDIVIDER_MUXC("DIVC"), .OUTDIVIDER_MUXD("DIVD"),
        .CLKI_DIV(B_IDIV), .CLKOP_ENABLE("ENABLED"), .CLKOP_DIV(4),
        .CLKOP_CPHASE(3), .CLKOP_FPHASE(0), .FEEDBK_PATH("CLKOP"), .CLKFB_DIV(B_FDIV),
        // step 35: CLKOS = 22x a quarter period later (+ 1 VCO cycle of 4)
        .CLKOS_ENABLE("ENABLED"), .CLKOS_DIV(4), .CLKOS_CPHASE(4), .CLKOS_FPHASE(0)
    ) u_pll22 (
        .RST(1'b0), .STDBY(1'b0), .CLKI(pll_in), .CLKOP(c22), .CLKFB(c22), .CLKINTFB(),
        .CLKOS(c22q),
        .PHASESEL0(1'b0), .PHASESEL1(1'b0), .PHASEDIR(1'b1), .PHASESTEP(1'b1),
        .PHASELOADREG(1'b1), .PLLWAKESYNC(1'b0), .ENCLKOP(1'b0), .LOCK(lock22)
    );
    assign lock16 = lock14;
`else
    // simulation: N output cycles per 12 input cycles, re-phased every 12
`ifdef TG68_PLL7M
    // from the 7 MHz clock: 20 / 16 / 22 per cycle, so 240 / 192 / 264 per 12
    pll_model #(.N(240)) u_pll14 (.clk_in(clk_7m), .clk_out(c14), .lock(lock14));
    pll_model #(.N(192)) u_pll16 (.clk_in(clk_7m), .clk_out(c16), .lock(lock16));
    pll_model #(.N(264)) u_pll22 (.clk_in(clk_7m), .clk_out(c22), .lock(lock22));
`else
    pll_model #(.N(20)) u_pll14 (.clk_in(c12), .clk_out(c14), .lock(lock14));   // v2.0: 20x
    pll_model #(.N(16)) u_pll16 (.clk_in(c12), .clk_out(c16), .lock(lock16));
    pll_model #(.N(22)) u_pll22 (.clk_in(c12), .clk_out(c22), .lock(lock22));   // exp-22x
`endif
    // step 35: the quarter-phase outputs, a quarter of each period later
    // (transport delays; the periods of 85.13 MHz x 20/12, 16/12, 22/12)
    reg c14q_m = 1'b0, c16q_m = 1'b0, c22q_m = 1'b0;
    always @(c14) c14q_m <= #(7.0478 / 4.0) c14;
    always @(c16) c16q_m <= #(8.8098 / 4.0) c16;
    always @(c22) c22q_m <= #(6.4071 / 4.0) c22;
    assign c14q = c14q_m; assign c16q = c16q_m; assign c22q = c22q_m;
`endif
    // the glitch-free switch: one enable per source, changed on that
    // source's falling edge; on only once the others are seen off
    reg s12 = 1'b1, e12 = 1'b1;   // power-on: 12x
    reg s14 = 1'b0, e14 = 1'b0;
    reg s16 = 1'b0, e16 = 1'b0;
    reg s22 = 1'b0, e22 = 1'b0;   // exp-22x
    always @(negedge c12) begin s12 <= (sel == 2'd0) && !e14 && !e16 && !e22; e12 <= s12; end
    always @(negedge c14) begin s14 <= (sel == 2'd1) && !e12 && !e16 && !e22; e14 <= s14; end
    always @(negedge c16) begin s16 <= (sel == 2'd2) && !e12 && !e14 && !e22; e16 <= s16; end
    always @(negedge c22) begin s22 <= (sel == 2'd3) && !e12 && !e14 && !e16; e22 <= s22; end
    wire mux = (c12 & e12) | (c14 & e14) | (c16 & e16) | (c22 & e22);
    assign cur = e22 ? 2'd3 : e16 ? 2'd2 : e14 ? 2'd1 : 2'd0;
    // step 35: the quarter-phase clock, the same kind of switch on the same
    // sel (12x: c12 itself). It only clocks the two extra 7M samplers.
    reg q12 = 1'b1, f12 = 1'b1;
    reg q14 = 1'b0, f14 = 1'b0;
    reg q16 = 1'b0, f16 = 1'b0;
    reg q22 = 1'b0, f22 = 1'b0;
    always @(negedge c12)  begin q12 <= (sel == 2'd0) && !f14 && !f16 && !f22; f12 <= q12; end
    always @(negedge c14q) begin q14 <= (sel == 2'd1) && !f12 && !f16 && !f22; f14 <= q14; end
    always @(negedge c16q) begin q16 <= (sel == 2'd2) && !f12 && !f14 && !f22; f16 <= q16; end
    always @(negedge c22q) begin q22 <= (sel == 2'd3) && !f12 && !f14 && !f16; f22 <= q22; end
    wire muxq = (c12 & f12) | (c14q & f14) | (c16q & f16) | (c22q & f22);
`ifdef YOSYS
    DCCA u_gbuf (.CLKI(mux), .CE(1'b1), .CLKO(clk));
    if (QUARTER != 0) begin : g_q
        DCCA u_gbufq (.CLKI(muxq), .CE(1'b1), .CLKO(clkq));   // step 35
    end else begin : g_noq
        assign clkq = clk;
    end
`elsif CAL_DRIFT
    // sim (tb_top.sv CAL_DRIFT): no delay at first, then 0.25 ns from
    // 300 us on, which moves the rising-edge 7M sample into the tb's
    // 0.05-0.45 ns 7M jitter: the stream in use (rising, at 12x) starts to
    // move and the top level must swap to the falling one by itself
    reg  clk_d = 1'b0;
    real dly   = 0.0;
    initial begin #300000; dly = 0.25; end
    always @(mux) clk_d <= #(dly) mux;
    assign clk = clk_d;
    reg  clkq_d = 1'b0;
    wire muxq_s = (QUARTER != 0) ? muxq : mux;
    always @(muxq_s) clkq_d <= #(dly) muxq_s;
    assign clkq = clkq_d;
`elsif CAL_TEST
    // sim (tb_top.sv CAL_TEST): an insertion delay of half a 12x period plus
    // 0.2 ns, so at 12x the falling-edge 7M sample lands inside the tb's
    // 0-0.4 ns 7M jitter and the calibration must pick the rising stream
    // (a transport delay: a delayed continuous assign is inertial and would
    // swallow the 14x / 16x half periods, which are shorter than the delay)
    reg clk_d = 1'b0;
    always @(mux) clk_d <= #(6.073) mux;
    assign clk = clk_d;
    reg clkq_d = 1'b0;
    wire muxq_s = (QUARTER != 0) ? muxq : mux;
    always @(muxq_s) clkq_d <= #(6.073) muxq_s;
    assign clkq = clkq_d;
`else
    assign clk = mux;
    assign clkq = (QUARTER != 0) ? muxq : mux;
`endif
end endgenerate
endmodule

`ifndef YOSYS
// Behavioural PLL for Verilator: N cycles of clk_out for every 12 cycles of
// clk_in, re-phased at the start of each group of 12, so it stays locked to
// the 7M grid exactly as the real PLL does. lock rises after a few groups.
module pll_model #(parameter integer N = 14) (
    input  wire clk_in,
    output reg  clk_out = 1'b0,
    output reg  lock = 1'b0
);
    integer   n_in = 0, groups = 0, k;
    realtime  t0 = 0, half = 0;
    reg       go = 1'b0;
    always @(posedge clk_in) begin
        if (n_in == 0) begin
            if (t0 > 0) begin
                half = ($realtime - t0) / (2.0 * N);
                groups = groups + 1;
                if (groups > 4) lock <= 1'b1;
                go = ~go;
            end
            t0 = $realtime;
        end
        n_in = (n_in == 11) ? 0 : n_in + 1;
    end
    // each group: N cycles, the last low half cut short by the next group
    always @(go) begin
        for (k = 0; k < 2 * N - 1; k = k + 1) begin
            clk_out = ~clk_out;
            #(half);
        end
        clk_out = 1'b0;
    end
endmodule
`endif
`default_nettype wire
