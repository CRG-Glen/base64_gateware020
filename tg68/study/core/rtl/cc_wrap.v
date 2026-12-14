// Standalone top for place and route: the core has more ports than the
// package has pins. Every core input comes straight from a register (a
// shift register fed by one pin); every core output goes straight into a
// register, and those are folded into four registered XOR pins a clock
// later. So a path that ends or starts in u_core's ports sees no wrapper
// logic: only the register.
module cc_wrap #(parameter SH_OUTREG = 0, parameter OPREG = 0, parameter DECREG = 0) (
    input        clk,
    input        rst_n,
    input        sin,
    output reg [3:0] fold
);
    reg rst;
    reg [70:0] s;
    always @(posedge clk) begin
        rst <= ~rst_n;
        s <= {s[69:0], sin ^ s[70] ^ s[57]};
    end

    wire [30:0] f_addr;
    wire [31:0] d_addr, d_wdata;
    wire        d_req, d_we, sup;
    wire [1:0]  d_size;
    wire [2:0]  d_kind;
    wire [3:0]  cacr;

    cc_core #(.SH_OUTREG(SH_OUTREG), .OPREG(OPREG), .DECREG(DECREG)) u_core (
        .clk(clk), .rst(rst),
        .f_addr(f_addr), .f_data(s[31:0]), .f_valid(s[33:32]),
        .d_addr(d_addr), .d_wdata(d_wdata), .d_req(d_req), .d_we(d_we),
        .d_size(d_size), .d_kind(d_kind), .d_rdata(s[65:34]), .d_done(s[66]),
        .d_pair(s[67]), .ipl(s[70:68]), .cacr(cacr), .sup(sup));

    reg [106:0] o;
    always @(posedge clk) begin
        o <= {sup, cacr, d_kind, d_size, d_we, d_req, d_wdata, d_addr, f_addr};
        fold <= {^o[106:81], ^o[80:54], ^o[53:27], ^o[26:0]};
    end
endmodule
