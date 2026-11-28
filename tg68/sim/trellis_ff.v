// Simulation model of the ECP5 TRELLIS_FF primitive, for the modes the
// placed SDRAM read capture uses (step 26d, scripts/gen_dq_cap.py): rising
// clock, CEMUX "CE" or "1", LSRMUX "LSR", SRMODE "LSR_OVER_CE" (a
// synchronous set/reset that wins over CE), power-up value = REGSET as on
// the chip. Not read by yosys (synth_ecp5 has the real cell).
`timescale 1ns/1ps
module TRELLIS_FF #(parameter GSR = "ENABLED", parameter CEMUX = "1", parameter CLKMUX = "CLK",
                    parameter LSRMUX = "LSR", parameter REGSET = "RESET", parameter SRMODE = "LSR_OVER_CE")
                   (input wire CLK, input wire LSR, input wire CE, input wire DI, input wire M, output reg Q);
    localparam SRV = (REGSET == "SET") ? 1'b1 : 1'b0;
    initial Q = SRV;
    initial if (CLKMUX != "CLK" || LSRMUX != "LSR" || SRMODE != "LSR_OVER_CE" || (CEMUX != "CE" && CEMUX != "1"))
        $display("ERROR trellis_ff.v: mode not modelled (%m)");
    always @(posedge CLK)
        if (LSR)                       Q <= SRV;
        else if (CEMUX == "1" || CE)   Q <= DI;
endmodule
