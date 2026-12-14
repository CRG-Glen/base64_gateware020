// Bus-side registers: AR (data address), DOUT, DIN, the request and the
// stall. ARCH.md section 10 (data port).
// d_rdata is the word pair at the address; d_done answers a request, and
// d_pair says both words of a long were served. A long that gets one word
// is done in two parts (AR + 2).
module cc_mem (
    input         clk,
    input         rst,
    input         run,
    input  [2:0]  mem,        // 0 none, 1 read, 2 write, 3 read for modify, 4 interrupt acknowledge
    input  [1:0]  msz,
    input         ar_ld,
    input  [31:0] au,
    input  [31:0] res,
    input  [31:0] d_rdata,
    input         d_done,
    input         d_pair,
    output reg [31:0] ar,
    output reg [31:0] din,
    output [31:0] d_addr,
    output [31:0] d_wdata,
    output reg    d_req,
    output reg    d_we,
    output reg [1:0] d_size,
    output reg [2:0] d_kind,
    output reg    busy,
    output reg    stall
);
    reg [31:0] dout;
    reg part2;
    wire req = run & (mem != 3'd0);
    wire last = (d_size != 2'd2) | d_pair | part2;
    wire fin = busy & d_done & last;

    wire [15:0] hi = d_rdata[31:16];
    wire [7:0]  by = ar[0] ? hi[7:0] : hi[15:8];

    assign d_addr = ar;
    assign d_wdata = part2 ? {dout[15:0], dout[15:0]} : dout;

    always @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0; stall <= 1'b0; d_req <= 1'b0; part2 <= 1'b0;
        end else begin
            if (req) begin
                busy <= 1'b1; d_req <= 1'b1; part2 <= 1'b0;
                d_we <= mem == 3'd2; d_size <= msz; d_kind <= mem;
            end else if (busy & d_done) begin
                if (last) begin busy <= 1'b0; d_req <= 1'b0; part2 <= 1'b0; end
                else part2 <= 1'b1;
            end
            stall <= busy & ~fin;
        end
        if (run & ar_ld) ar <= au;
        else if (busy & d_done & ~last) ar <= ar + 32'd2;

        if (req & (mem == 3'd2))
            dout <= (msz == 2'd0) ? {4{res[7:0]}} : (msz == 2'd1) ? {2{res[15:0]}} : res;

        if (busy & d_done & ~d_we) case (d_size)
            2'd0: din <= {{24{by[7]}}, by};
            2'd1: din <= {{16{hi[15]}}, hi};
            default: if (part2) din[15:0] <= hi; else din <= d_rdata;
        endcase
    end
endmodule
