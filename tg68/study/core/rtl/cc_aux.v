// MOVEM's mask and its priority encoder, the bitfield mask generator.
`include "cc_defs.vh"
module cc_aux (
    input         clk,
    input         run,
    input  [4:0]  misc,
    input  [31:0] ext,
    input  [31:0] b,
    input         rev,           // -(An): the mask is the other way round
    output reg [3:0] mm_rn,
    output        mm_last,       // at most one register left
    output [31:0] bfmask
);
    reg [15:0] mm;
    wire [15:0] mm_in = (misc == `M_MML) ? ext[31:16] : mm & (mm - 16'd1);
    reg [3:0] pe;
    integer i;
    always @* begin
        pe = 4'd0;
        for (i = 15; i >= 0; i = i - 1) if (mm_in[i]) pe = i[3:0];
    end
    always @(posedge clk) if (run & (misc == `M_MML || misc == `M_MMS)) begin
        mm <= mm_in;
        mm_rn <= pe ^ {4{rev}};
    end
    assign mm_last = (mm & (mm - 16'd1)) == 16'b0;

    // bitfield: offset and width (0 = 32); bit 31 is offset 0
    reg [4:0] off, wid;
    always @(posedge clk) if (run) begin
        if (misc == `M_BF)  begin off <= b[10:6]; wid <= b[4:0]; end
        if (misc == `M_BFO) off <= b[4:0];
        if (misc == `M_BFW) wid <= b[4:0];
    end
    wire [5:0] endp = {1'b0, off} + {1'b0, wid};       // one past the last bit
    wire       wrap = endp[5] | (wid == 5'b0);
    reg [31:0] m;
    always @* for (i = 0; i < 32; i = i + 1)
        m[31 - i] = wrap ? ((i >= off) || (i < endp[4:0])) : ((i >= off) && (i < endp[4:0]));
    assign bfmask = m;
endmodule
