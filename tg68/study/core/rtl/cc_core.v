// Compact microcoded 68020 core, study phase 2: datapath and sequencer for
// synthesis and timing. The microcode and decode ROMs hold PLACEHOLDER
// contents; this does not execute 68020 code yet (phase 3).
`include "cc_defs.vh"
module cc_core #(
    parameter UCODE = "mem/ucode.mem",
    parameter DECODE = "mem/decode.mem",
    parameter SH_OUTREG = 0,
    // Timing probes, NOT working pipelines (no forwarding, the microcode's
    // timing is not adjusted): 1 registers the register file's two read
    // ports, 2 also registers its write port. They measure the stages of
    // the micro-op separately. 0 is the design of ARCH.md.
    parameter OPREG = 0,
    parameter DECREG = 0
) (
    input         clk,
    input         rst,
    // fetch port
    output [30:0] f_addr,
    input  [31:0] f_data,
    input  [1:0]  f_valid,
    // data port
    output [31:0] d_addr,
    output [31:0] d_wdata,
    output        d_req,
    output        d_we,
    output [1:0]  d_size,
    output [2:0]  d_kind,
    input  [31:0] d_rdata,
    input         d_done,
    input         d_pair,
    // the rest
    input  [2:0]  ipl,
    output [3:0]  cacr,
    output        sup
);
    wire [71:0] mir;
    wire [15:0] ir;
    wire        ir_an;
    wire [1:0]  isz;
    wire [3:0]  dr_fn;
    wire [2:0]  dr_cc, dr_mf;
    wire [31:0] ext;
    wire [30:0] ipc, pc;
    wire        disp_now, lc_zero;
    wire [1:0]  take, qcnt;
    wire [15:0] q0, q1, q2, qn0;
    wire        q_full;

    wire [31:0] qa, qb, a, b, beff, res, au, r, ar, din;
    wire [32:0] sum;
    wire        sub, bit_z, bcd_c, x, cond_i, cond_u, p_hc, p_c, p_sub;
    wire [15:0] sr;
    wire        irq_pend, trace;
    wire [7:0]  vec;
    wire [31:0] sh_y, mul_lo, mul_hi, mul_w, diva, dq_lo, dq_hi, bfmask;
    wire        sh_c, sh_v, sh_xw;
    wire [3:0]  mm_rn;
    wire        mm_empty, busy, stall;

    // ---- microcode fields ------------------------------------------
    wire [4:0] misc = mir[`U_MISC];
    wire [2:0] mem  = mir[`U_MEM];
    wire [3:0] fn  = (mir[`U_FN] == 4'd15) ? dr_fn : mir[`U_FN];
    wire [2:0] mf  = (mir[`U_FN] == 4'd15) ? dr_mf : mir[`U_MF];
    wire [2:0] cc  = (mir[`U_CC] == 3'd5) ? dr_cc : mir[`U_CC];
    wire [1:0] wsz = (mir[`U_WSZ] == 2'd3) ? isz : mir[`U_WSZ];
    wire [1:0] msz = (mir[`U_MSZ] == 2'd3) ? isz : mir[`U_MSZ];

    // ---- hold: everything here comes from registers -----------------
    wire hold = stall | (busy & (mem != 3'd0)) | (mir[`U_Q] > qcnt) |
                (disp_now & ~q_full);
    wire run = ~hold & ~rst;
    wire redirect = run & (mir[`U_AUD] == 2'd2) & (~mir[`U_CRED] | cond_u);

    // ---- register numbers -------------------------------------------
    function [4:0] rsel(input [2:0] s);
        case (s)
            3'd0: rsel = {1'b0, ir_an, ir[2:0]};
            3'd1: rsel = {2'b00, ir[11:9]};
            3'd2: rsel = {2'b01, ir[11:9]};
            3'd3: rsel = {1'b0, ext[31:28]};
            3'd4: rsel = {2'b00, ext[18:16]};
            3'd5: rsel = 5'b01111;
            3'd6: rsel = {1'b1, mir[`U_RT]};
            default: rsel = {1'b0, mm_rn};
        endcase
    endfunction
    wire [4:0] aa = rsel(mir[`U_RA]);
    wire [4:0] ab = rsel(mir[`U_RB]);
    wire [4:0] wa = rsel(mir[`U_RW]);
    wire       we = run & mir[`U_WE];
    wire [2:0] wel = {3{we}} & {wsz == 2'd2, wsz != 2'd0, 1'b1};
    wire [31:0] wd = mir[`U_RWS] ? au : res;

    wire [31:0] qa_c, qb_c;
    wire [4:0]  wa_w;
    wire [2:0]  wel_w;
    wire [31:0] wd_w;
    cc_regfile u_rf (.clk(clk), .aa(aa), .ab(ab), .wa(wa_w), .we(wel_w), .wd(wd_w),
                     .qa(qa_c), .qb(qb_c));
    generate
        if (OPREG >= 1) begin : g_opreg
            reg [31:0] qa_r, qb_r;
            always @(posedge clk) if (run) begin qa_r <= qa_c; qb_r <= qb_c; end
            assign qa = qa_r; assign qb = qb_r;
        end else begin : g_opcomb
            assign qa = qa_c; assign qb = qb_c;
        end
        if (OPREG >= 2) begin : g_wreg
            reg [31:0] wd_r; reg [4:0] wa_r; reg [2:0] wel_r;
            always @(posedge clk) begin wd_r <= wd; wa_r <= wa; wel_r <= wel; end
            assign wd_w = wd_r; assign wa_w = wa_r; assign wel_w = wel_r;
        end else begin : g_wcomb
            assign wd_w = wd; assign wa_w = wa; assign wel_w = wel;
        end
    endgenerate

    cc_alu u_alu (
        .asel(mir[`U_ASEL]), .bsel(mir[`U_BSEL]), .fn(fn), .mf(mf), .sz(wsz),
        .qa(qa), .qb(qb), .pc(pc), .ar(ar), .din(din), .sr(sr), .diva(diva),
        .r(r), .ext(ext), .ir(ir), .bfmask(bfmask), .vec(vec), .x(x),
        .cond_i(cond_i), .p_hc(p_hc), .p_c(p_c), .p_sub(p_sub),
        .sh_y(sh_y), .mul_lo(mul_lo), .mul_hi(mul_hi), .mul_w(mul_w),
        .dq_lo(dq_lo), .dq_hi(dq_hi),
        .a(a), .b(b), .beff(beff), .sum(sum), .res(res), .sub(sub),
        .bit_z(bit_z), .bcd_c(bcd_c));

    cc_au u_au (.aub(mir[`U_AUB]), .auo(mir[`U_AUO]), .sz(wsz), .qa(qa), .qb(qb),
                .ipc(ipc), .ar(ar), .din(din), .ext(ext), .ir(ir), .au(au));

    wire sh_reg = misc == `M_SHR;
    cc_shift #(.OUTREG(SH_OUTREG)) u_sh (
        .clk(clk), .run(run), .load(sh_reg | (misc == `M_SHM)), .a(a),
        .n(sh_reg ? (ir[5] ? b[5:0] : {2'b0, ir[11:9] == 3'b0, ir[11:9]}) : 6'd1),
        .kind(sh_reg ? ir[4:3] : ir[10:9]), .left(ir[8]), .sz(wsz), .xin(x),
        .y(sh_y), .c(sh_c), .v(sh_v), .xw(sh_xw));

    cc_muldiv u_md (
        .clk(clk), .run(run), .mul_ld(misc == `M_MUL), .dqh_ld(misc == `M_DQH),
        .dql_ld(misc == `M_DQL), .div_step(misc == `M_DIV), .a(a), .b(b),
        .res(res), .sum(sum), .mul_lo(mul_lo), .mul_hi(mul_hi), .mul_w(mul_w),
        .diva(diva), .dq_lo(dq_lo), .dq_hi(dq_hi));

    cc_flags u_fl (
        .clk(clk), .rst(rst), .run(run), .cc(cc), .sz(wsz), .misc(misc),
        .cond(mir[`U_COND]), .res(res), .a(a), .beff(beff), .cout(sum[32]),
        .sub(sub), .bit_z(bit_z), .bcd_c(bcd_c), .sh_c(sh_c), .sh_v(sh_v),
        .sh_xw(sh_xw), .ir(ir), .ext(ext), .din(din[7:0]),
        .kvec(mir[64:57]), .ipl(ipl), .lc_zero(lc_zero), .mm_empty(mm_empty),
        .r(r), .sr(sr), .x(x), .cond_i(cond_i), .cond_u(cond_u), .p_hc(p_hc),
        .p_c(p_c), .p_sub(p_sub), .sup(sup), .irq_pend(irq_pend),
        .trace(trace), .vec(vec), .cacr(cacr));

    cc_aux u_aux (.clk(clk), .run(run), .misc(misc), .ext(ext), .b(b),
                  .rev(ir[5:3] == 3'b100), .mm_rn(mm_rn), .mm_empty(mm_empty),
                  .bfmask(bfmask));

    cc_fetch u_fetch (
        .clk(clk), .rst(rst), .run(run), .redirect(redirect), .au(au),
        .take(take), .f_data(f_data), .f_valid(f_valid), .f_addr(f_addr),
        .q0(q0), .q1(q1), .q2(q2), .qn0(qn0), .qcnt(qcnt), .q_full(q_full),
        .pc(pc));

    cc_mem u_mem (
        .clk(clk), .rst(rst), .run(run), .mem(mem), .msz(msz),
        .ar_ld(mir[`U_AUD] == 2'd1), .au(au), .res(res), .d_rdata(d_rdata),
        .d_done(d_done), .d_pair(d_pair), .ar(ar), .din(din), .d_addr(d_addr),
        .d_wdata(d_wdata), .d_req(d_req), .d_we(d_we), .d_size(d_size),
        .d_kind(d_kind), .busy(busy), .stall(stall));

    cc_seq #(.UCODE(UCODE), .DECODE(DECODE), .DECREG(DECREG)) u_seq (
        .clk(clk), .rst(rst), .run(run), .redirect(redirect), .q0(q0), .q1(q1),
        .q2(q2), .qn0(qn0), .pc(pc), .cond_u(cond_u), .sup(sup),
        .irq_pend(irq_pend), .trace(trace), .b_lo(b[5:0]), .mir(mir), .ir(ir),
        .ir_an(ir_an), .isz(isz), .dr_fn(dr_fn), .dr_cc(dr_cc), .dr_mf(dr_mf),
        .ext(ext), .ipc(ipc), .disp_now(disp_now), .take(take),
        .lc_zero(lc_zero));
endmodule
