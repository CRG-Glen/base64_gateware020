// Compact microcoded 68020 core, study phase 3: the two-clock micro-op.
// Every register in the core is enabled by ce, which is high every second
// clock (UOP2T = 1), so each micro-op has two fabric clocks from register
// to register, and the ports change and are sampled only at clocks with
// ce. UOP2T = 0 gives the one-clock micro-op of phase 2 (it does not close
// at 85 MHz: for comparison in simulation only).
`include "cc_defs.vh"
module cc_core #(
    parameter UCODE = "mem/ucode.mem",
    parameter DECODE = "mem/decode.mem",
    parameter UOP2T = 1
) (
    input         clk,
`ifdef CC_PHCLK
    input         ph_clk,
`endif
    input         rst,
    output        ce,
    // fetch port (cc_fetch.v)
    output [30:0] f_addr,
    input  [31:0] f_data,
    input  [1:0]  f_valid,
    // data port (cc_mem.v)
    output [31:0] d_addr,
    output [31:0] d_addr_n,
    output [31:0] d_wdata,
    output        d_req,
    output        d_we,
    output [1:0]  d_size,
    input  [31:0] d_rdata,
    input         d_done,
    // the rest
    input  [2:0]  ipl,
    output [3:0]  cacr,
    output        sup
);
    // Phase 4: with CC_PHCLK the phase register has a clock pin of its own
    // (the same clock, on a second pin of the standalone top), so that
    // nextpnr reports the paths that start at it, phase -> every enable, as
    // a domain crossing with its own longest delay. A measurement only.
    reg ph = 1'b0;
`ifdef CC_PHCLK
    always @(posedge ph_clk) ph <= ~ph;
`else
    always @(posedge clk) ph <= ~ph;
`endif
    assign ce = UOP2T ? ph : 1'b1;

    wire [`UW-1:0] mir;
    wire [15:0] ir;
    wire        ir_an;
    wire [1:0]  isz;
    wire [3:0]  dr_fn;
    wire [2:0]  dr_cc, dr_mf;
    wire [31:0] ext;
    wire [15:0] xw;
    wire [30:0] ipc, pc;
    wire        disp_now, disp_short, lc_zero;
    wire [1:0]  take, qcnt, qeff;
    wire [15:0] q0, q1, q2, qn0;

    wire [31:0] qa, qb, a, b, beff, res, au, r, ar, din;
    wire [32:0] sum;
    wire        sub, bit_z, bcd_c, x, cond_i, cond_u, p_hc, p_c, p_sub;
    wire [15:0] sr;
    wire        irq_pend, trace;
    wire [7:0]  vec;
    wire        vfmt, mc_ok;
    wire [3:0]  creg;
    wire [31:0] sh_y, mul_lo, mul_hi, mul_w, diva, dq_lo, dq_hi, bfmask;
    wire        sh_c, sh_v, sh_xw;
    wire [3:0]  mm_rn;
    wire        mm_last, busy;

    // ---- microcode fields ------------------------------------------
    wire [5:0] misc = mir[`U_MISC];
    wire [2:0] mem  = mir[`U_MEM];
    wire [3:0] fn  = (mir[`U_FN] == 4'd15) ? dr_fn : mir[`U_FN];
    wire [2:0] mf  = (mir[`U_FN] == 4'd15) ? dr_mf : mir[`U_MF];
    wire [2:0] cc0 = (mir[`U_CC] == 3'd5) ? dr_cc : mir[`U_CC];
    wire [2:0] cc  = ((misc == `M_SHS) & lc_zero) ? 3'd0 : cc0;
    wire [1:0] wsz = (mir[`U_WSZ] == 2'd3) ? isz : mir[`U_WSZ];
    wire [1:0] msz = (mir[`U_MSZ] == 2'd3) ? isz : mir[`U_MSZ];
    wire       ar_ld = mir[`U_AUD] == 2'd1;
    // flags and the shifter work at the size of the memory operand, or of
    // the register write
    wire [1:0] fsz = (mem != 3'd0) ? msz : wsz;

    // ---- hold: everything here comes from registers -----------------
    // A micro-op that uses DIN or starts an access waits for the access in
    // flight; the others go on beside it.
    wire uses_mem = (mir[`U_ASEL] == 3'd3) | (mir[`U_BSEL] == 4'd5) | (mir[`U_AUO] == 4'd7) |
                    (misc == `M_VECD) | (mem != 3'd0);
    wire hold = (uses_mem & busy) | (qeff > qcnt) | disp_short;
    // Phase 4: `go` is the micro-op's decision without the phase, `run` is
    // go in the clocks with ce. Everything that ends in a register enabled
    // by ce, or at a port (sampled only with ce), takes `go`: it comes from
    // registers alone, so those paths have their two clocks. `run` goes
    // only to enables that have no ce of their own (the register file's
    // write, the shifter, the multiplier and divider, MOVEM's mask). That
    // leaves phase -> enable as the only one-clock paths in the core.
    wire go = ~hold & ~rst;
    wire run = ce & go;
    wire redirect = go & (mir[`U_AUD] == 2'd2) & (~mir[`U_CRED] | cond_u);
    // a brief-format displacement taken from a 68020 full-format word
    // or MOVEC with a control register number TG68K has not got
    wire ill = go & (((mir[`U_AUO] == 4'd5) & ext[24]) | ((misc == `M_MCCHK) & ~mc_ok));
    // Stage A1: a privileged micro-op in user mode. It writes no register,
    // and the sequencer goes to the privilege violation as it goes to the
    // illegal instruction for `ill`. Both come from registers.
    wire privv = go & ~sup & ((misc == `M_PRIV) | ((misc == `M_SRI) & (isz == 2'd1)));
    wire [5:0] misc_f = (misc != `M_SRI) ? misc : (isz == 2'd0) ? `M_CCR : sup ? `M_SR : `M_NONE;

    // ---- register numbers -------------------------------------------
    function [4:0] rsel(input [2:0] s, input [3:0] rt);
        case (s)
            3'd0: rsel = {1'b0, ir_an, ir[2:0]};
            3'd1: rsel = {2'b00, ir[11:9]};
            3'd2: rsel = {2'b01, ir[11:9]};
            3'd3: rsel = {1'b0, ext[31:28]};
            3'd4: rsel = rt[1] ? {1'b0, xw[15:12]} :                      // the second word's registers:
                         {2'b00, rt[0] ? xw[14:12] : xw[2:0]};      // index, Dl, Dh
            3'd5: rsel = 5'b01111;
            3'd6: rsel = {1'b1, rt};
            default: rsel = {1'b0, mm_rn};
        endcase
    endfunction
    wire [4:0] aa = rsel(mir[`U_RA], mir[`U_RT]);
    wire [4:0] ab = rsel(mir[`U_RB], mir[`U_RT]);
    wire [4:0] wa = rsel(mir[`U_RW], mir[`U_RTW]);        // stage A1: the write port's own field
    wire       we = run & mir[`U_WE] & ~((misc == `M_DBW) & cond_i) & ~privv;
    wire [2:0] wel = {3{we}} & {wsz == 2'd2, wsz != 2'd0, 1'b1};
    wire [31:0] wd = mir[`U_RWS] ? au : res;

    cc_regfile u_rf (.clk(clk), .aa(aa), .ab(ab), .wa(wa), .we(wel), .wd(wd),
                     .qa(qa), .qb(qb));

    cc_alu u_alu (
        .asel(mir[`U_ASEL]), .bsel(mir[`U_BSEL]), .fn(fn), .mf(mf),
        .ksz(msz), .isz(isz),
        .qa(qa), .qb(qb), .pc(pc), .ar(ar), .din(din), .sr(sr), .diva(diva),
        .r(r), .ext(ext), .ir(ir), .bfmask(bfmask), .vec(vec), .vfmt(vfmt),
        .creg(creg), .bsp(mir[28]), .x(x),
        .cond_i(cond_i), .p_hc(p_hc), .p_c(p_c), .p_sub(p_sub),
        .sh_y(sh_y), .mul_lo(mul_lo), .mul_hi(mul_hi), .mul_w(mul_w),
        .dq_lo(dq_lo), .dq_hi(dq_hi),
        .a(a), .b(b), .beff(beff), .sum(sum), .res(res), .sub(sub),
        .bit_z(bit_z), .bcd_c(bcd_c));

    cc_au u_au (.aub(mir[`U_AUB]), .auo(mir[`U_AUO]), .ksz(msz), .qa(qa), .qb(qb),
                .ipc(ipc), .ar(ar), .din(din), .ext(ext), .xw(xw), .ir(ir), .au(au));

    // the shifter: a register shift takes its count from the instruction,
    // a memory shift is by one. ROXL/ROXR go a bit a micro-op (M_SHS), the
    // loop counter has the count.
    wire sh_reg = misc == `M_SHR;
    wire [5:0] sh_n = ir[5] ? b[5:0] : {2'b0, ir[11:9] == 3'b0, ir[11:9]};
    wire [1:0] sh_kind = sh_reg ? ir[4:3] : ir[10:9];
    cc_shift u_sh (
        .clk(clk), .run(run), .load(sh_reg | (misc == `M_SHM)),
        .step((misc == `M_SHS) & ~lc_zero), .stop((misc == `M_SHS) & lc_zero), .a(a),
        .n((sh_reg & (sh_kind != 2'd2)) ? sh_n : 6'd1),
        .kind(sh_kind), .left(ir[8]), .sz(fsz), .xin(x),
        .y(sh_y), .c(sh_c), .v(sh_v), .xw(sh_xw));

    cc_muldiv u_md (
        .clk(clk), .run(run), .mul_ld(misc == `M_MUL), .sgn(xw[11]), .dqh_ld(misc == `M_DQH),
        .dql_ld(misc == `M_DQL), .div_step(misc == `M_DIV), .a(a), .b(b),
        .res(res), .sum(sum), .mul_lo(mul_lo), .mul_hi(mul_hi), .mul_w(mul_w),
        .diva(diva), .dq_lo(dq_lo), .dq_hi(dq_hi));

    cc_flags u_fl (
        .clk(clk), .ce(ce), .rst(rst), .run(go), .cc(cc), .sz(fsz), .misc(misc_f),
        .cond(mir[`U_COND]), .res(res), .a(a), .beff(beff), .cout(sum[32]),
        .sub(sub), .bit_z(bit_z), .bcd_c(bcd_c), .sh_c(sh_c), .sh_v(sh_v),
        .sh_xw(sh_xw), .ir(ir), .ext(ext), .xw(xw), .din(din[15:0]),
        .kvec(mir[`U_K]), .ipl(ipl), .lc_zero(lc_zero), .mm_last(mm_last),
        .r(r), .sr(sr), .x(x), .cond_i(cond_i), .cond_u(cond_u), .p_hc(p_hc),
        .p_c(p_c), .p_sub(p_sub), .sup(sup), .irq_pend(irq_pend),
        .trace(trace), .vec(vec), .vfmt(vfmt), .creg(creg), .mc_ok(mc_ok), .cacr(cacr));

    cc_aux u_aux (.clk(clk), .run(run), .misc(misc), .ext(ext), .b(b),
                  .rev(ir[5:3] == 3'b100), .mm_rn(mm_rn), .mm_last(mm_last),
                  .bfmask(bfmask));

    cc_fetch u_fetch (
        .clk(clk), .ce(ce), .rst(rst), .run(go), .redirect(redirect), .au(au),
        .take(take), .f_data(f_data), .f_valid(f_valid), .f_addr(f_addr),
        .q0(q0), .q1(q1), .q2(q2), .qn0(qn0), .qcnt(qcnt), .pc(pc));

    cc_mem u_mem (
        .clk(clk), .ce(ce), .rst(rst), .run(go), .mem(mem), .msz(msz),
        .ar_ld(ar_ld), .au(au), .res(res), .d_rdata(d_rdata),
        .d_done(d_done), .ar(ar), .din(din), .d_addr(d_addr), .d_addr_n(d_addr_n),
        .d_wdata(d_wdata), .d_req(d_req), .d_we(d_we), .d_size(d_size),
        .busy(busy));

    cc_seq #(.UCODE(UCODE), .DECODE(DECODE)) u_seq (
        .clk(clk), .ce(ce), .rst(rst), .run(go), .redirect(redirect), .ill(ill | privv),
        .ab_priv(privv), .q0(q0), .q1(q1), .q2(q2), .qn0(qn0), .qcnt(qcnt), .pc(pc),
        .cond_u(cond_u), .sup(sup), .irq_pend(irq_pend), .trace(trace),
        .b_lo(b[5:0]), .sh_n(sh_n), .mir(mir), .ir(ir), .ir_an(ir_an), .isz(isz),
        .dr_fn(dr_fn), .dr_cc(dr_cc), .dr_mf(dr_mf), .ext(ext), .xw(xw), .ipc(ipc),
        .disp_now(disp_now), .disp_short(disp_short), .qeff(qeff), .take(take),
        .lc_zero(lc_zero));
endmodule
