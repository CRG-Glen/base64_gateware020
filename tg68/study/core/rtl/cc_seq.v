// Micro-sequencer, microcode ROM, decode ROM, the instruction register
// pipeline. ARCH.md 4.2 and 5.
//
// Pipeline: ua (the microcode ROM's address, chosen in clock t) -> rom_q
// (t + 1) -> mir (runs in t + 2). The word after a jump always runs.
// The decode ROM reads the queue's next head word on every edge, so dq is
// always the decode of q0.
`include "cc_defs.vh"
module cc_seq #(
    parameter UCODE = "mem/ucode.mem",
    parameter DECODE = "mem/decode.mem",
    parameter DECREG = 0      // timing probe: a register after the decode ROM
) (
    input         clk,
    input         rst,
    input         run,
    input         redirect,
    input  [15:0] q0,
    input  [15:0] q1,
    input  [15:0] q2,
    input  [15:0] qn0,        // q0 after this edge
    input  [30:0] pc,
    input         cond_u,
    input         sup,
    input         irq_pend,
    input         trace,
    input  [5:0]  b_lo,
    output reg [71:0] mir,
    output reg [15:0] ir,
    output reg    ir_an,      // IR[5:3] is not Dn
    output reg [1:0] isz,     // the instruction's size
    output reg [3:0] dr_fn,
    output reg [2:0] dr_cc,
    output reg [2:0] dr_mf,
    output reg [31:0] ext,
    output reg [30:0] ipc,
    output        disp_now,
    output [1:0]  take,
    output        lc_zero
);
    localparam [9:0] A_ILL = 10'h3F0, A_PRIV = 10'h3F2, A_IRQ = 10'h3F4;

    (* ram_style = "block" *) reg [71:0] rom [0:1023];
    (* ram_style = "block" *) reg [35:0] dec [0:1023];
    initial $readmemh(UCODE, rom);
    initial $readmemh(DECODE, dec);

    reg [71:0] rom_q;
    reg [35:0] dq_m, dq_r;
    wire [35:0] dq = DECREG ? dq_r : dq_m;
    reg [9:0]  upc, rs0, rs1;
    reg [5:0]  lc;
    reg        single_r, flush, disp_d;

    wire [2:0] seq = mir[`U_SEQ];
    wire [9:0] nxt = mir[`U_NEXT];
    wire [4:0] misc = mir[`U_MISC];

    assign disp_now = (seq == `SEQ_END) | single_r | flush;
    wire rep = (seq == `SEQ_REP) & ~cond_u & ~disp_now;
    wire seq_ce = run & ~rep;
    wire disp = seq_ce & disp_now;

    // ---- decode of the head word -----------------------------------
    wire [3:0] code = (q0[5:3] == 3'd7) ? {1'b1, q0[2:0]} : {1'b0, q0[5:3]};
    function [15:0] modeset(input [3:0] s);
        case (s)
            4'd0: modeset = 16'h1F7F;   // all
            4'd1: modeset = 16'h1F7D;   // data
            4'd2: modeset = 16'h1F7C;   // memory
            4'd3: modeset = 16'h0F64;   // control
            4'd4: modeset = 16'h037F;   // alterable
            4'd5: modeset = 16'h037D;   // data alterable
            4'd6: modeset = 16'h037C;   // memory alterable
            4'd7: modeset = 16'h0364;   // control alterable
            4'd8: modeset = 16'h0374;   // control alterable or -(An)
            4'd9: modeset = 16'h0F6C;   // control or (An)+
            4'd10: modeset = 16'h0F65;  // Dn or control
            4'd11: modeset = 16'h0365;  // Dn or control alterable
            4'd12: modeset = 16'h0001;  // Dn
            4'd13: modeset = 16'h0F7D;  // data, not immediate
            4'd14: modeset = 16'h0F7C;  // memory, not immediate
            default: modeset = 16'h0003;
        endcase
    endfunction
    reg [15:0] memb, mset;
    integer i;
    always @* for (i = 0; i < 16; i = i + 1) begin
        mset = modeset(i[3:0]);
        memb[i] = mset[code];
    end
    wire ok = memb[dq[`D_MODES]];

    wire [1:0] hsz = (dq[`D_SIZE] == 2'd3) ? q0[7:6] : dq[`D_SIZE];
    wire [1:0] elen = (code == 4'd9) ? 2'd2 :
                      (code == 4'd12) ? ((hsz == 2'd2) ? 2'd2 : 2'd1) :
                      (code == 4'd5 || code == 4'd6 || code == 4'd8 ||
                       code == 4'd10 || code == 4'd11) ? 2'd1 : 2'd0;
    wire [2:0] dea = dq[`D_EA];
    wire ea_on = (dea == 3'd1) | (dea == 3'd2) | (dea == 3'd3);
    wire [1:0] n_take = 2'd1 + (ea_on ? elen : dq[`D_LEN]);
    wire exc = irq_pend | trace;
    wire [9:0] daddr = exc ? A_IRQ :
                       (dq[`D_PRIV] & ~sup) ? A_PRIV :
                       ((dea != 3'd0) & ~ok) ? A_ILL :
                       ea_on ? {3'b001, dea[1:0], code, 1'b0} :
                       (dea == 3'd4) ? (dq[`D_ENTRY] | {7'b0, q0[5:3]}) :
                       dq[`D_ENTRY];
    assign take = disp ? n_take : (run ? mir[`U_Q] : 2'd0);

    // ---- next microcode address ------------------------------------
    wire [3:0] code2 = (ir[8:6] == 3'd7) ? {1'b1, ir[11:9]} : {1'b0, ir[8:6]};
    wire [9:0] upc1 = upc + 10'd1;
    reg [9:0] ua;
    always @* begin
        if (rst) ua = 10'd0;
        else if (disp_now) ua = daddr;
        else case (seq)
            `SEQ_JUMP, `SEQ_CALL: ua = nxt;
            `SEQ_RET: ua = rs0;
            `SEQ_DST: ua = {nxt[9:4], code2};
            `SEQ_JCC: ua = cond_u ? nxt : upc1;
            default: ua = upc1;
        endcase
    end

    always @(posedge clk) dq_m <= dec[qn0[15:6]];
    always @(posedge clk) dq_r <= dq_m;
    always @(posedge clk) if (seq_ce | rst) rom_q <= rom[ua];

    always @(posedge clk) begin
        if (rst | redirect | flush) mir <= 72'b0;
        else if (seq_ce) mir <= rom_q;

        if (rst) begin
            flush <= 1'b0; single_r <= 1'b0; disp_d <= 1'b0; upc <= 10'd0;
        end else begin
            if (redirect) begin
                flush <= 1'b1; single_r <= 1'b0;
            end else if (seq_ce) begin
                if (disp_now) flush <= 1'b0;
                single_r <= disp_now & dq[`D_SINGLE] & ~exc;
            end
            if (seq_ce) begin
                upc <= ua;
                disp_d <= disp_now;
                if (disp & ea_on & ok) begin rs1 <= rs0; rs0 <= dq[`D_ENTRY]; end
                else if (~disp_now & seq == `SEQ_CALL) begin rs1 <= rs0; rs0 <= upc1; end
                else if (~disp_now & seq == `SEQ_RET) rs0 <= rs1;
            end
        end

        if (run) begin
            if (misc == `M_LC_B) lc <= b_lo;
            else if (misc == `M_LC_K) lc <= nxt[5:0];
            else if (seq == `SEQ_REP) lc <= lc - 6'd1;
        end
    end
    assign lc_zero = lc == 6'd0;

    // ---- instruction register pipeline -----------------------------
    reg [15:0] ir_p;
    reg [31:0] ext_p;
    reg [30:0] ipc_p;
    reg [3:0]  fn_p;
    reg [2:0]  cc_p, mf_p;
    reg [1:0]  sz_p;
    always @(posedge clk) begin
        if (disp) begin
            ir_p <= q0; ext_p <= {q1, q2}; ipc_p <= pc + 31'd1;
            fn_p <= dq[`D_FN]; cc_p <= dq[`D_CC]; mf_p <= dq[`D_MF]; sz_p <= hsz;
        end
        if (seq_ce & disp_d) begin
            ir <= ir_p; ir_an <= |ir_p[5:3]; isz <= sz_p;
            dr_fn <= fn_p; dr_cc <= cc_p; dr_mf <= mf_p;
            ext <= ext_p; ipc <= ipc_p;
        end else if (run & (mir[`U_Q] != 2'd0))
            ext <= {q0, q1};
    end
endmodule
