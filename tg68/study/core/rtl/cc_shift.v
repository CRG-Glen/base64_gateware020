// Barrel shifter in LUTs. ARCH.md 3.4. The operand and the count are
// registered by one micro-op; the result is on the result bus in the next
// (OUTREG = 0) or the one after (OUTREG = 1).
// Left shifts are right shifts of the bit-reversed operand. Byte and word
// operands are replicated so that one 32-bit rotate serves every size.
// ROXL/ROXR: one bit a micro-op (the fill is X), looped by microcode.
module cc_shift #(parameter OUTREG = 0) (
    input         clk,
    input         run,      // (the caller's clock enable is in it)
    input         load,
    input         step,     // shift the register itself by its count (ROXL/ROXR, a bit a micro-op)
    input         stop,     // count <= 0: the result is the register
    input  [31:0] a,
    input  [5:0]  n,
    input  [1:0]  kind,     // 0 AS, 1 LS, 2 ROX, 3 RO
    input         left,
    input  [1:0]  sz,
    input         xin,
    output [31:0] y,
    output        c,
    output        v,
    output        xw
);
    reg [31:0] x;
    integer i;
    reg [31:0] xr, yy;
    reg [5:0]  cnt;
    reg [1:0]  k, s;
    reg        l;
    always @(posedge clk) if (run) begin
        if (load) begin x <= a; cnt <= n; k <= kind; l <= left; s <= sz; end
        else if (step) x <= yy;
        else if (stop) cnt <= 6'd0;
    end


    always @* for (i = 0; i < 32; i = i + 1)
        case (s)
            2'd0: xr[i] = l ? x[7 - (i % 8)]   : x[i % 8];
            2'd1: xr[i] = l ? x[15 - (i % 16)] : x[i % 16];
            default: xr[i] = l ? x[31 - i] : x[i];
        endcase

    wire [31:0] r0 = cnt[0] ? {xr[0],    xr[31:1]}  : xr;
    wire [31:0] r1 = cnt[1] ? {r0[1:0],  r0[31:2]}  : r0;
    wire [31:0] r2 = cnt[2] ? {r1[3:0],  r1[31:4]}  : r1;
    wire [31:0] r3 = cnt[3] ? {r2[7:0],  r2[31:8]}  : r2;
    wire [31:0] rot = cnt[4] ? {r3[15:0], r3[31:16]} : r3;

    wire [6:0] w = (s == 2'd0) ? 7'd8 : (s == 2'd1) ? 7'd16 : 7'd32;
    wire       over = {1'b0, cnt} >= w;              // everything shifted out
    wire [6:0] keepn = over ? 7'd0 : w - {1'b0, cnt};
    wire       msb = (s == 2'd0) ? x[7] : (s == 2'd1) ? x[15] : x[31];
    wire       fill = (k == 2'd0) ? (msb & ~l) : (k == 2'd2) ? xin : 1'b0;

    // thermometer masks from the count (no per-bit comparators)
    wire [31:0] keep = keepn[5] ? 32'hFFFFFFFF : ~(32'hFFFFFFFF << keepn[4:0]);
    wire [31:0] wm = (s == 2'd0) ? 32'h000000FF : (s == 2'd1) ? 32'h0000FFFF : 32'hFFFFFFFF;
    wire [31:0] vm = (cnt[5] ? 32'hFFFFFFFF : ~(32'hFFFFFFFE << cnt[4:0])) & wm;
    wire [31:0] yr = (k == 2'd3) ? rot : (rot & keep) | ({32{fill}} & ~keep);

    always @* for (i = 0; i < 32; i = i + 1)
        if (!l) yy[i] = yr[i];
        else if (s == 2'd0) yy[i] = yr[(39 - i) % 8];      // 7 - i below 8; above: don't care
        else if (s == 2'd1) yy[i] = yr[(47 - i) % 16];
        else yy[i] = yr[31 - i];

    wire nz = cnt != 6'd0;
    // a ROXL/ROXR by 0 leaves C = X
    wire cc = nz ? ((k != 2'd3 && ({1'b0, cnt} > w)) ? fill : rot[31]) : ((k == 2'd2) & xin);
    wire any1 = |(xr & vm);
    wire any0 = |(~xr & vm);
    wire vv = l & (k == 2'd0) & any1 & (any0 | over);
    wire xx = nz & (k != 2'd3);

    generate if (OUTREG) begin : g_reg
        reg [31:0] y_r; reg c_r, v_r, x_r;
        always @(posedge clk) if (run) begin
            y_r <= yy; c_r <= cc; v_r <= vv; x_r <= xx;
        end
        assign y = y_r; assign c = c_r; assign v = v_r; assign xw = x_r;
    end else begin : g_comb
        assign y = yy; assign c = cc; assign v = vv; assign xw = xx;
    end endgenerate
endmodule
