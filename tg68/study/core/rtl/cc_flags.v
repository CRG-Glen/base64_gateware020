// Status register, flags and conditions. ARCH.md 3.2 and 4.2.
// A micro-op registers its result and the flag "material" (operand sign
// bits, carries); the flags themselves are resolved from those registers
// in the following clock (ccr_now), so no zero detect follows the adder.
`include "cc_defs.vh"
module cc_flags (
    input         clk,
    input         ce,
    input         rst,
    input         run,
    input  [2:0]  cc,        // effective flag rule of this micro-op
    input  [1:0]  sz,
    input  [5:0]  misc,
    input  [4:0]  cond,
    input  [31:0] res,
    input  [31:0] a,
    input  [31:0] beff,
    input         cout,
    input         sub,
    input         bit_z,
    input         bcd_c,
    input         sh_c,
    input         sh_v,
    input         sh_xw,
    input  [15:0] ir,
    input  [31:0] ext,
    input  [15:0] xw,        // the instruction's second word
    input  [15:0] din,
    input  [8:0]  kvec,      // the microcode word's constant: {frame format $2, vector number}
    input  [2:0]  ipl,
    input         lc_zero,
    input         mm_last,
    output reg [31:0] r,
    output [15:0] sr,
    output        x,
    output        cond_i,
    output reg    cond_u,
    output reg    p_hc,
    output        p_c,
    output reg    p_sub,
    output        sup,
    output reg    irq_pend,
    output        trace,
    output reg [7:0] vec,
    output reg    vfmt,      // the frame is format $2 (with the instruction's address)
    output [3:0]  creg,      // MOVEC from SFC, DFC, CACR (by ext), 0 for the others
    output        mc_ok,     // ext names a control register TG68K has
    output reg [3:0] cacr
);
    // SR as TG68K keeps it in 68020 mode: T1, T0 and M are stored (T0 and M
    // do nothing), bit 11 is 0.
    reg       t, s, t0, m;
    reg       sdrop;         // the last write of SR or CCR took S from 1 to 0
    reg [2:0] sfc, dfc;
    wire [11:0] mcn = ext[27:16];
    assign mc_ok = (mcn == 12'h000) | (mcn == 12'h001) | (mcn == 12'h002) |
                   (mcn[11:3] == 9'h100 && mcn[2:0] <= 3'd4);
    assign creg = (mcn == 12'h000) ? {1'b0, sfc} : (mcn == 12'h001) ? {1'b0, dfc} :
                  (mcn == 12'h002) ? {2'b00, cacr[1:0]} : 4'b0;
    reg [2:0] im, ipl_r;
    reg [4:0] ccr;           // X N Z V C

    reg [2:0] p_cc;
    reg [1:0] p_sz;
    reg [2:0] p_am, p_bm;    // operand sign bits at long, word, byte
    reg       p_x16, p_x8, p_c32, p_dc, p_dv, p_xw, p_bz, p_zst;

    wire z8  = r[7:0] == 8'b0;
    wire z16 = z8 & (r[15:8] == 8'b0);
    wire z32 = z16 & (r[31:16] == 16'b0);
    wire n  = (p_sz == 2'd0) ? r[7] : (p_sz == 2'd1) ? r[15] : r[31];
    wire z  = (p_sz == 2'd0) ? z8 : (p_sz == 2'd1) ? z16 : z32;
    wire cr = (p_sz == 2'd0) ? p_x8 ^ r[8] : (p_sz == 2'd1) ? p_x16 ^ r[16] : p_c32;
    wire c  = cr ^ p_sub;
    wire am = (p_sz == 2'd0) ? p_am[0] : (p_sz == 2'd1) ? p_am[1] : p_am[2];
    wire bm = (p_sz == 2'd0) ? p_bm[0] : (p_sz == 2'd1) ? p_bm[1] : p_bm[2];
    wire v  = (am == bm) & (n != am);
    assign p_c = p_x8 ^ r[8];

    reg [4:0] ccr_now;
    always @* case (p_cc)
        3'd1: ccr_now = {ccr[4], n, z & (~p_zst | ccr[2]), 2'b00};
        3'd2: ccr_now = {c, n, z, v, c};
        3'd3: ccr_now = {c, n, z & ccr[2], v, c};
        3'd4: ccr_now = {ccr[4:3], p_bz, ccr[1:0]};
        3'd5: ccr_now = {p_dc, ccr[3], z8 & ccr[2], ccr[1], p_dc};          // BCD
        3'd6: ccr_now = {p_xw ? p_dc : ccr[4], n, z, p_dv, p_dc};
        3'd7: ccr_now = {ccr[4], n, z, v, c};
        default: ccr_now = ccr;
    endcase
    assign x = ccr_now[4];
    assign sr = {t, t0, s, m, 1'b0, im, 3'b000, ccr_now};
    assign sup = s;
    assign trace = t;

    function cc_eval(input [3:0] k, input [4:0] f);
        reg nn, zz, vv, cy, q;
        begin
            nn = f[3]; zz = f[2]; vv = f[1]; cy = f[0];
            case (k[3:1])
                3'd0: q = 1'b1;
                3'd1: q = ~cy & ~zz;
                3'd2: q = ~cy;
                3'd3: q = ~zz;
                3'd4: q = ~vv;
                3'd5: q = ~nn;
                3'd6: q = nn == vv;
                default: q = (nn == vv) & ~zz;
            endcase
            cc_eval = q ^ k[0];
        end
    endfunction
    assign cond_i = cc_eval(ir[11:8], ccr_now);

    always @* case (cond)
        5'd0: cond_u = 1'b1;
        5'd1: cond_u = cond_i;
        5'd2: cond_u = z;
        5'd3: cond_u = n;
        5'd4: cond_u = lc_zero;
        5'd5: cond_u = mm_last;
        5'd6: cond_u = s;
        5'd7: cond_u = ~mm_last;
        5'd8: cond_u = ~cond_i & ~z;          // DBcc: go round again
        5'd9: cond_u = ~xw[10];               // MULx.L: a 32-bit result
        5'd10: cond_u = ext[23];
        5'd11: cond_u = ext[22];
        5'd12: cond_u = ext[21];
        5'd13: cond_u = ext[20];
        5'd14: cond_u = ext[18];
        5'd15: cond_u = |ext[17:16];
        5'd16: cond_u = ccr_now[1];           // V (TRAPV)
        5'd17: cond_u = ~vfmt;                // the frame is format $0
        5'd18: cond_u = din[15:12] == 4'h2;   // RTE: the frame read is format $2
        5'd19: cond_u = mcn == 12'h800;       // MOVEC: USP
        5'd20: cond_u = mcn == 12'h801;       // MOVEC: VBR
        5'd21: cond_u = ~sdrop;               // SRFIN: the stack pointers stay
        // CHK, in the micro-op after the compare Dn - bound, which came after
        // a micro-op that set N from Dn: Dn < 0 (N as registered) or Dn > bound
        5'd22: cond_u = ccr[3] | cc_eval(4'b1110, ccr_now);
        default: cond_u = 1'b0;
    endcase

    always @(posedge clk) if (ce) begin
        ipl_r <= ipl;
        irq_pend <= (ipl_r > im) | (ipl_r == 3'd7);
        if (rst) begin
            t <= 1'b0; s <= 1'b1; im <= 3'd7; ccr <= 5'b0; p_cc <= 3'd0;
            t0 <= 1'b0; m <= 1'b0; cacr <= 4'b0; sfc <= 3'b0; dfc <= 3'b0; vfmt <= 1'b0;
        end else if (run) begin
            r     <= res;
            p_cc  <= cc;
            p_sz  <= sz;
            p_am  <= {a[31], a[15], a[7]};
            p_bm  <= {beff[31], beff[15], beff[7]};
            p_x16 <= a[16] ^ beff[16];
            p_x8  <= a[8] ^ beff[8];
            p_hc  <= a[4] ^ beff[4];
            p_c32 <= cout;
            p_sub <= sub;
            p_dc  <= (cc == 3'd6) ? sh_c : bcd_c;
            p_dv  <= sh_v;
            p_xw  <= sh_xw;
            p_bz  <= bit_z;
            p_zst <= misc == `M_ZST;
            ccr   <= ccr_now;
            case (misc)
                `M_SR:    begin t <= res[15]; t0 <= res[14]; s <= res[13]; m <= res[12]; im <= res[10:8]; ccr <= res[4:0];
                                sdrop <= s & ~res[13]; end
                `M_CCR:   begin ccr <= res[4:0]; sdrop <= 1'b0; end
                `M_SUPER: begin s <= 1'b1; t <= 1'b0; end
                `M_IPL:   im <= ipl_r;
                `M_CREGW: case (mcn)
                    12'h000: sfc <= res[2:0];
                    12'h001: dfc <= res[2:0];
                    12'h002: cacr <= res[3:0];
                    default: ;
                endcase
                `M_VECK:  begin vec <= kvec[7:0]; vfmt <= kvec[8]; end
                `M_VECT:  begin vec <= {4'b0010, ir[3:0]}; vfmt <= 1'b0; end
                `M_VECI:  vec <= {5'b00011, ipl_r};
                `M_VECD:  vec <= din[7:0];
                default: ;
            endcase
        end
    end
endmodule
