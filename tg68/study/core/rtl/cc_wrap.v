// Standalone top for place and route: the core has more ports than the
// package has pins. Every core input comes straight from a register (a
// shift register fed by one pin); every core output goes straight into a
// register, and those are folded into four registered XOR pins a clock
// later. So a path that ends or starts in u_core's ports sees no wrapper
// logic: only the register.
// Phase 3: the core is built here with UOP2T = 0 (no clock enable), and
// this top's clock is the micro-op clock: half the fabric clock. That is
// the two-clock micro-op as a divided clock, which nextpnr can time by
// itself: the target is 42.56 MHz at 12x.
// Phase 4: -DCC_PHCLK builds the clock-enable form instead (UOP2T = 1, the
// fabric clock on clk) with the core's phase register on a clock pin of
// its own, clk2: nextpnr then gives phase -> enable its own number
// (scripts/pnr_ce.sh). The paths inside clk are then two-clock paths that
// nextpnr times as one.
module cc_wrap (
    input        clk,
`ifdef CC_PHCLK
    input        clk2,
`endif
    input        rst_n,
    input        sin,
    output reg [3:0] fold
);
    reg rst;
    reg [69:0] s;
    always @(posedge clk) begin
        rst <= ~rst_n;
        s <= {s[68:0], sin ^ s[69] ^ s[57]};
    end

    wire [30:0] f_addr;
    wire [31:0] d_addr, d_wdata;
    wire        d_req, d_we, sup, ce;
    wire [1:0]  d_size;
    wire [3:0]  cacr;

`ifdef CC_PHCLK
    cc_core #(.UOP2T(1)) u_core (
        .clk(clk), .ph_clk(clk2), .rst(rst), .ce(ce),
`else
    cc_core #(.UOP2T(0)) u_core (
        .clk(clk), .rst(rst), .ce(ce),
`endif
        .f_addr(f_addr), .f_data(s[31:0]), .f_valid(s[33:32]),
        .d_addr(d_addr), .d_wdata(d_wdata), .d_req(d_req), .d_we(d_we),
        .d_size(d_size), .d_rdata(s[65:34]), .d_done(s[66]),
        .ipl(s[69:67]), .cacr(cacr), .sup(sup));

    reg [103:0] o;
    always @(posedge clk) begin
        o <= {sup, cacr, d_size, d_we, d_req, d_wdata, d_addr, f_addr};
        fold <= {^o[103:78], ^o[77:52], ^o[51:26], ^o[25:0]};
    end
endmodule
