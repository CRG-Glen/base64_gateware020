// Phase 4, a timing probe (not an adapter): the core with both caches'
// block RAMs and tag compares on its ports, as ADAPTER.md section 3 has
// them, to measure the hit paths:
//   core -> f_addr / d_addr_n -> cache RAM address       (ends at the RAM)
//   cache RAM -> tag compare -> f_valid / d_done -> core  (starts at the RAM)
// The geometry is tg68_bus.v's: two banks (even and odd words) of 2,048
// entries, a 16-bit word and a 14-bit tag each; the data cache's even bank
// reads the next row for an address at 2 mod 4. Misses, fills and the
// rest of the adapter are not here: a miss is answered from the wrapper's
// shift register, and so are the instruction cache's fills. The data
// cache is written through by the core's writes.
// Like cc_wrap this is the divided-clock form (UOP2T = 0, the top's clock
// is the micro-op clock: 42.56 MHz at 12x), so a RAM read on every edge
// is the read "at a clock with ce", and nextpnr's own number is the
// two-clock budget.
module cc_wrapc (
    input        clk,
    input        rst_n,
    input        sin,
    output reg [3:0] fold
);
    reg rst;
    reg [119:0] s;
    always @(posedge clk) begin
        rst <= ~rst_n;
        s <= {s[118:0], sin ^ s[119] ^ s[57]};
    end

    wire [30:0] f_addr;
    wire [31:0] d_addr, d_addr_n, d_wdata, f_data, d_rdata;
    wire [1:0]  f_valid, d_size;
    wire        d_req, d_we, d_done, sup, ce;
    wire [3:0]  cacr;

    cc_core #(.UOP2T(0)) u_core (
        .clk(clk), .rst(rst), .ce(ce),
        .f_addr(f_addr), .f_data(f_data), .f_valid(f_valid),
        .d_addr(d_addr), .d_addr_n(d_addr_n), .d_wdata(d_wdata), .d_req(d_req), .d_we(d_we),
        .d_size(d_size), .d_rdata(d_rdata), .d_done(d_done),
        .ipl(s[69:67]), .cacr(cacr), .sup(sup));

    function [13:0] tag_of(input [30:0] wa);     // a word address
        tag_of = {1'b1, wa[30:23] == 8'h08, wa[30:23] == 8'h00, wa[22:12]};
    endfunction

    // ---- instruction cache ----
    (* ram_style = "block" *) reg [29:0] ic_e [0:2047];
    (* ram_style = "block" *) reg [29:0] ic_o [0:2047];
    reg [29:0] iq_e, iq_o;
    reg [30:0] fq;
    wire [10:0] i_re = f_addr[11:1] + {10'b0, f_addr[0]};   // even bank: the next row at 2 mod 4
    always @(posedge clk) begin
        iq_e <= ic_e[i_re]; iq_o <= ic_o[f_addr[11:1]];
        fq <= f_addr;
        if (s[100] & ~s[81]) ic_e[s[80:70]] <= s[111:82];
        if (s[100] &  s[81]) ic_o[s[80:70]] <= s[111:82];
    end
    wire [13:0] i_want = tag_of(fq);
    wire i_he = cacr[0] & (iq_e[29:16] == (fq[0] ? tag_of(fq + 31'd1) : i_want));
    wire i_ho = cacr[0] & (iq_o[29:16] == i_want);
    wire [1:0] i_nw = fq[0] ? (i_ho ? (i_he ? 2'd2 : 2'd1) : 2'd0)
                            : (i_he ? (i_ho ? 2'd2 : 2'd1) : 2'd0);
    // a miss's answer comes from registers (here: the shift register)
    assign f_valid = (i_nw != 2'd0) ? i_nw : s[33:32];
    assign f_data  = (i_nw != 2'd0) ? (fq[0] ? {iq_o[15:0], iq_e[15:0]} : {iq_e[15:0], iq_o[15:0]}) : s[31:0];

    // ---- data cache ----
    (* ram_style = "block" *) reg [29:0] dc_e [0:2047];
    (* ram_style = "block" *) reg [29:0] dc_o [0:2047];
    reg [29:0] dq_e, dq_o;
    wire [10:0] d_re = d_addr_n[12:2] + {10'b0, d_addr_n[1]};
    // write-through of a whole word, a clock after the core's request (from registers)
    reg        w_e, w_o; reg [10:0] w_ra; reg [29:0] w_d;
    always @(posedge clk) begin
        dq_e <= dc_e[d_re]; dq_o <= dc_o[d_addr_n[12:2]];
        w_e <= d_req & d_we & ~d_addr[1]; w_o <= d_req & d_we & d_addr[1];
        w_ra <= d_addr[12:2]; w_d <= {tag_of(d_addr[31:1]), d_wdata[31:16]};
        if (w_e) dc_e[w_ra] <= w_d;
        if (w_o) dc_o[w_ra] <= w_d;
    end
    wire [30:0] dwa = d_addr[31:1];
    wire [13:0] d_want = tag_of(dwa);
    wire d_he = cacr[0] & (dq_e[29:16] == (dwa[0] ? tag_of(dwa + 31'd1) : d_want));
    wire d_ho = cacr[0] & (dq_o[29:16] == d_want);
    wire d_long = (d_size == 2'd2);
    wire d_hit = (dwa[0] ? d_ho : d_he) & (~d_long | (dwa[0] ? d_he : d_ho));
    wire [31:0] d_pair = dwa[0] ? {dq_o[15:0], dq_e[15:0]} : {dq_e[15:0], dq_o[15:0]};
    wire [31:0] d_hitd = d_addr[0] ? {d_pair[23:0], 8'b0} : d_pair;
    assign d_done  = d_req & (d_we | d_hit | s[66]);
    assign d_rdata = d_hit ? d_hitd : s[65:34];

    reg [71:0] o;
    always @(posedge clk) begin
        o <= {sup, cacr, d_size, d_we, d_req, d_wdata, d_addr[31:0]};
        fold <= {^o[71:54], ^o[53:36], ^o[35:18], ^o[17:0]};
    end
endmodule
