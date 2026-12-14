// ALU: A and B muxes, the adder, the logic unit, the miscellaneous group,
// the result mux. ARCH.md 3.2. Purely combinational.
module cc_alu (
    input  [2:0]  asel,
    input  [3:0]  bsel,
    input  [3:0]  fn,        // effective (the microcode's or the instruction's)
    input  [2:0]  mf,
    input  [1:0]  ksz,       // the size constant: the micro-op's memory size
    input  [1:0]  isz,       // the instruction's size
    input  [31:0] qa,
    input  [31:0] qb,
    input  [30:0] pc,
    input  [31:0] ar,
    input  [31:0] din,
    input  [15:0] sr,
    input  [31:0] diva,
    input  [31:0] r,         // last result (registered)
    input  [31:0] ext,
    input  [15:0] ir,
    input  [31:0] bfmask,
    input  [7:0]  vec,
    input         vfmt,      // frame format $2
    input  [3:0]  creg,      // MOVEC's small registers
    input         bsp,       // B input 15: 0 CCR, 1 creg
    input         x,
    input         cond_i,    // the instruction's condition (Scc)
    input         p_hc,      // BCD: half carry material, carry, subtract
    input         p_c,
    input         p_sub,
    input  [31:0] sh_y,
    input  [31:0] mul_lo,
    input  [31:0] mul_hi,
    input  [31:0] mul_w,
    input  [31:0] dq_lo,
    input  [31:0] dq_hi,
    output reg [31:0] a,
    output reg [31:0] b,
    output [31:0] beff,
    output [32:0] sum,
    output reg [31:0] res,
    output        sub,
    output        bit_z,
    output        bcd_c
);
    always @* case (asel)
        3'd0: a = qa;
        3'd1: a = {pc, 1'b0};
        3'd2: a = ar;
        3'd3: a = din;
        3'd4: a = {16'b0, sr};
        3'd5: a = 32'b0;
        3'd6: a = diva;
        default: a = r;
    endcase

    always @* case (bsel)
        4'd0: b = qb;
        4'd1: b = {{16{ext[31]}}, ext[31:16]};
        4'd2: b = ext;
        4'd3: b = {28'b0, ir[11:9] == 3'b0, ir[11:9]};          // ADDQ/SUBQ 1 to 8
        4'd4: b = {{24{ir[7]}}, ir[7:0]};                       // MOVEQ
        4'd5: b = din;
        4'd6: b = {29'b0, ksz == 2'd2, ksz == 2'd1, ksz == 2'd0}; // 1, 2, 4
        4'd7: b = bfmask;
        4'd8: b = {18'b0, vfmt, 3'b0, vec, 2'b0};               // a frame's format and vector offset
        4'd9: b = 32'b0;
        4'd10: b = {24'b0, ext[23:16]};
        4'd11: b = 32'hFFFFFFFF;
        4'd12: b = (isz == 2'd2) ? ext : {{16{ext[31]}}, ext[31:16]};   // immediate
        4'd13: b = (isz == 2'd1) ? {{16{qb[15]}}, qb[15:0]} : qb;       // ADDA.W and the like
        4'd14: b = {22'b0, vec, 2'b0};                          // the vector offset
        4'd15: b = bsp ? {28'b0, creg} : {27'b0, sr[4:0]};
        default: b = 32'b0;
    endcase

    assign sub = (fn == 4'd1) | (fn == 4'd3);
    wire   usex = (fn == 4'd2) | (fn == 4'd3);
    wire   cin = sub ^ (usex & x);
    assign beff = b ^ {32{sub}};
    assign sum = {1'b0, a} + {1'b0, beff} + {32'b0, cin};

    reg [31:0] lg;
    always @* case (fn[1:0])
        2'd0: lg = a & b;
        2'd1: lg = a | b;
        2'd2: lg = (fn[3]) ? a : a ^ b;     // 6 eor, 14 pass A
        default: lg = b;
    endcase

    // bit operations: the bit number is modulo 8 on memory, 32 on Dn
    wire [4:0]  bn = b[4:0] & {{2{ir[5:3] == 3'b0}}, 3'b111};
    wire [31:0] oh = 32'b1 << bn;
    assign bit_z = ~a[bn];
    reg [31:0] bitr;
    always @* case (ir[7:6])
        2'd0: bitr = a;
        2'd1: bitr = a ^ oh;
        2'd2: bitr = a & ~oh;
        default: bitr = a | oh;
    endcase

    // BCD correction of the registered binary sum (a micro-op of its own)
    wire hc = p_hc ^ r[4];
    wire lo_adj = hc | (r[3:0] > 4'd9);
    wire [4:0] lo = p_sub ? {1'b0, r[3:0]} - (lo_adj ? 5'd6 : 5'd0)
                          : {1'b0, r[3:0]} + (lo_adj ? 5'd6 : 5'd0);
    wire [3:0] hi_in = p_sub ? r[7:4] - {3'b0, lo[4] & ~hc}
                             : r[7:4] + {3'b0, lo[4] & ~hc};
    wire hi_adj = p_c | (hi_in > 4'd9) | (~p_sub & lo[4] & ~hc & (r[7:4] == 4'd15));
    wire [3:0] hi = p_sub ? hi_in - (hi_adj ? 4'd6 : 4'd0)
                          : hi_in + (hi_adj ? 4'd6 : 4'd0);
    assign bcd_c = hi_adj;

    // BFFFO: first one from the top of the registered result
    reg [5:0] ffo;
    integer i;
    always @* begin
        ffo = 6'd32;
        for (i = 0; i < 32; i = i + 1)
            if (r[i]) ffo = 6'd31 - i[5:0];
    end

    reg [31:0] ms;
    always @* case (mf)
        3'd0: ms = {a[15:0], a[31:16]};
        3'd1: ms = {a[31:16], {8{a[7]}}, a[7:0]};
        3'd2: ms = {{16{a[15]}}, a[15:0]};
        3'd3: ms = {{24{a[7]}}, a[7:0]};
        3'd4: ms = {32{cond_i}};
        3'd5: ms = bitr;
        3'd6: ms = {r[31:8], hi, lo[3:0]};
        default: ms = {26'b0, ffo};
    endcase

    always @* case (fn)
        4'd0, 4'd1, 4'd2, 4'd3: res = sum[31:0];
        4'd4, 4'd5, 4'd6, 4'd7, 4'd14: res = lg;
        4'd8: res = sh_y;
        4'd9: res = mf[0] ? mul_w : mul_lo;
        4'd10: res = mul_hi;
        4'd11: res = dq_lo;
        4'd12: res = dq_hi;
        default: res = ms;
    endcase
endmodule
