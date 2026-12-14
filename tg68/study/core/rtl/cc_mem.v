// Bus-side registers: AR (data address), DOUT, DIN, the request.
// The data port: d_req with d_addr (a byte address, any alignment),
// d_size and d_we stays up until d_done is seen at a clock with ce. Data
// is left-aligned: a byte in [31:24], a word in [31:16]. The adapter
// splits an access that crosses its word pair (phase 2 had that in here).
// Everything is clocked with ce (the micro-op clock enable).
module cc_mem (
    input         clk,
    input         ce,
    input         rst,
    input         run,
    input  [2:0]  mem,        // 0 none, 1 read, 2 write
    input  [1:0]  msz,
    input         ar_ld,
    input  [31:0] au,
    input  [31:0] res,
    input  [31:0] d_rdata,
    input         d_done,
    output reg [31:0] ar,
    output reg [31:0] din,
    output [31:0] d_addr,
    output [31:0] d_addr_n,   // phase 4: d_addr after this edge, if an access starts (the data cache's read address)
    output [31:0] d_wdata,
    output reg    d_req,
    output reg    d_we,
    output reg [1:0] d_size,
    output reg    busy
);
    reg [31:0] dout, ma;      // ma: the access's own address, so AR can move on
    assign d_addr = ma;
    assign d_addr_n = ar_ld ? au : ar;
    assign d_wdata = dout;

    always @(posedge clk) if (ce) begin
        if (rst) begin
            busy <= 1'b0; d_req <= 1'b0;
        end else if (run & (mem != 3'd0)) begin
            busy <= 1'b1; d_req <= 1'b1;
            d_we <= mem == 3'd2; d_size <= msz;
            ma <= d_addr_n;
        end else if (busy & d_done) begin
            busy <= 1'b0; d_req <= 1'b0;
        end
        if (run & ar_ld) ar <= au;
        if (run & (mem == 3'd2))
            dout <= (msz == 2'd0) ? {res[7:0], 24'b0} : (msz == 2'd1) ? {res[15:0], 16'b0} : res;
        if (busy & d_done & ~d_we) case (d_size)
            2'd0: din <= {{24{d_rdata[31]}}, d_rdata[31:24]};
            2'd1: din <= {{16{d_rdata[31]}}, d_rdata[31:16]};
            default: din <= d_rdata;
        endcase
    end
endmodule
