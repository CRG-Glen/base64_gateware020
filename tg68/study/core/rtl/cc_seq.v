// Micro-sequencer, microcode ROM, decode ROM, the instruction register
// pipeline. ARCH.md 4.2 and 5, as rebuilt in phase 3. Clocked with ce.
//
// Pipeline: ua (the microcode ROM's address, chosen in micro-op t) ->
// rom_q (t + 1) -> mir (runs in t + 2). The word after a jump always runs.
// The decode ROM reads the queue's next head word on every edge, so dq is
// always the decode of q0.
//
// Dispatch (decode field EA):
//   0  entry                              (1 + LEN words; LEN 3: Bcc's length)
//   1  operand address, 2  operand read:  Dn -> entry, An -> entry + 2,
//      #imm -> entry + 4, memory -> the EA routine, then entry + 6
//   3  the EA routine that jumps (JMP)
//   4  entry + 2 * IR[5:3] (LEN 3: entry + 2 * IR[5:0])
//   5  an immediate first: Dn -> entry; memory -> entry + 2 (one word that
//      keeps the immediate and takes the EA's words), the EA routine
//      (read), then entry + 4
//   6  entry (one word), then the EA routine that jumps (JSR)
//   7  the EA routine that writes the address to An (LEA)
//   8  as 5, and #imm in the EA field is allowed: entry + 6 (ANDI, ORI,
//      EORI to CCR and SR), the immediate taken at dispatch (stage A1)
// Stage A1: a dispatch can also be an exception's. Fixed entry points:
// ILL $010 (no row, or a mode the row refuses), PRIV $012 (a privileged
// row in user mode), TRACE $014 (the instruction before was traced; this
// dispatch takes no word). A micro-op can end its instruction the same
// way (ill, with ab_priv for the privilege violation).
// EA routines are at {001, kind, code, 0}: kind 0 LEA, 1 address, 2 read,
// 3 jump; two words each. A one-word routine needs no sequencing of its
// own: the three-deep plan n1..n3 (what the next micro-ops' addresses are)
// is set at dispatch, so no micro-op is spent on getting from the EA
// routine to the execute routine or to the next instruction.
`include "cc_defs.vh"
module cc_seq #(
    parameter UCODE = "mem/ucode.mem",
    parameter DECODE = "mem/decode.mem"
) (
    input         clk,
    input         ce,
    input         rst,
    input         run,
    input         redirect,
    input         ill,        // this micro-op ends the instruction with an exception: illegal, or
    input         ab_priv,    // a privilege violation
    input  [15:0] q0,
    input  [15:0] q1,
    input  [15:0] q2,
    input  [15:0] qn0,        // q0 after this edge
    input  [1:0]  qcnt,
    input  [30:0] pc,
    input         cond_u,
    input         sup,
    input         irq_pend,
    input         trace,
    input  [5:0]  b_lo,
    input  [5:0]  sh_n,
    output reg [`UW-1:0] mir,
    output reg [15:0] ir,
    output reg    ir_an,      // IR[2:0] is an address register
    output reg [1:0] isz,     // the instruction's size
    output reg [3:0] dr_fn,
    output reg [2:0] dr_cc,
    output reg [2:0] dr_mf,
    output reg [31:0] ext,
    output reg [15:0] xw,     // the instruction's second word, kept
    output reg [30:0] ipc,
    output        disp_now,
    output        disp_short, // the queue has not got the next instruction's words
    output [1:0]  qeff,       // extension words this micro-op takes
    output [1:0]  take,
    output        lc_zero
);
    localparam [10:0] A_ILL = 11'h010, A_PRIV = 11'h012, A_TRC = 11'h014;
    localparam [1:0] N_NONE = 2'd0, N_EA = 2'd1, N_X = 2'd2, N_DISP = 2'd3;

    (* ram_style = "block" *) reg [`UW-1:0] rom [0:2047];
    (* ram_style = "block" *) reg [`DW-1:0] dec [0:1023];
    initial $readmemh(UCODE, rom);
    initial $readmemh(DECODE, dec);

    reg [`UW-1:0] rom_q;
    reg [`DW-1:0] dq;
    reg [10:0] upc, rs0, xaddr;
    reg [5:0]  lc;
    reg        flush, disp_d, ea_pend, p_xs;
    reg [1:0]  n1, n2, n3;

    wire [2:0] seq = mir[`U_SEQ];
    wire [10:0] nxt = mir[`U_NEXT];
    wire [5:0] misc = mir[`U_MISC];

    assign disp_now = (seq == `SEQ_END) | (n1 == N_DISP) | flush;
    wire rep = (seq == `SEQ_REP) & ~cond_u;
    wire seq_ce = run & ~rep;
    wire disp = seq_ce & disp_now & ~ill;

    // ---- EA mode code and extension words --------------------------
    function [3:0] code_f(input [5:0] e);
        code_f = (e[5:3] == 3'd7) ? {1'b1, e[2:0]} : {1'b0, e[5:3]};
    endfunction
    function [1:0] elen_f(input [3:0] c, input [1:0] sz);
        elen_f = (c == 4'd9) ? 2'd2 :
                 (c == 4'd12) ? ((sz == 2'd2) ? 2'd2 : 2'd1) :
                 (c == 4'd5 || c == 4'd6 || c == 4'd8 || c == 4'd10 || c == 4'd11) ? 2'd1 : 2'd0;
    endfunction
    function one_f(input [3:0] c);
        one_f = (c != 4'd6) & (c != 4'd11);
    endfunction

    // ---- decode of the head word -----------------------------------
    wire [3:0] code = code_f(q0[5:0]);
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
            default: modeset = 16'h1001;  // Dn or immediate
        endcase
    endfunction
    reg [15:0] memb, mset;
    integer i;
    always @* for (i = 0; i < 16; i = i + 1) begin
        mset = modeset(i[3:0]);
        memb[i] = mset[code];
    end

    wire [3:0] dea = dq[`D_EA];
    wire [10:0] ent = dq[`D_ENTRY];
    wire [1:0] hsz = (dq[`D_SIZE] == 2'd3) ? q0[7:6] : dq[`D_SIZE];
    wire [1:0] elen = elen_f(code, hsz);
    wire       one = one_f(code);
    wire is_var = (dea == 4'd1) | (dea == 4'd2);
    wire is5    = (dea == 4'd5) | (dea == 4'd8);
    // EA 8: as 5, and #imm as the "destination" is the CCR / SR form:
    // entry + 6, one word, the immediate taken at dispatch
    wire to_sr  = (dea == 4'd8) & (code == 4'd12);
    wire chk    = (dea != 3'd0) & (dea != 3'd4);
    // A 68020 full-format extension word (bit 8) is illegal here, but for
    // two forms as a source operand: (bd.l,An,Xn) and (bd.l,Xn), no memory
    // indirection. Their routines are in the unused slots 13 and 7.
    wire lea_dn = (dea == 4'd7) & (code == 4'd0);     // EXTB.L shares LEA's rows
    wire t_ea0  = (is_var & ~v_reg & ~v_imm) | (dea == 4'd3) | ((dea == 4'd7) & ~lea_dn);
    wire full   = ((code == 4'd6) | (code == 4'd11)) & q1[8] & (t_ea0 | (dea == 4'd6));
    wire fullok = (code == 4'd6) & ({q1[8], q1[6:0]} == 8'hB0) & (dea == 4'd2) & (dq[`D_LEN] == 2'd0);
    wire bad_i  = (chk & ~memb[dq[27:24]] & ~to_sr) | (full & ~fullok);
    wire bad_p  = dq[`D_PRIV] & ~sup;
    wire bad    = bad_i | bad_p;
    wire v_reg  = code[3:1] == 3'b000;
    wire v_imm  = code == 4'd12;
    wire t_ea   = t_ea0;
    wire t_pre  = (is5 & (code != 4'd0) & ~to_sr) | (dea == 4'd6);
    wire d6     = (dea == 4'd4) & (dq[`D_LEN] == 2'd3);
    wire [1:0] blen = (q0[7:0] == 8'h00) ? 2'd1 : (q0[7:0] == 8'hFF) ? 2'd2 : 2'd0;
    wire [1:0] len  = (dq[`D_LEN] != 2'd3) ? dq[`D_LEN] : (dea == 4'd0) ? blen : 2'd0;
    wire [1:0] kind = (dea == 4'd7) ? 2'd0 : (dea == 4'd1) ? 2'd1 :
                      (dea == 4'd3 || dea == 4'd6) ? 2'd3 : 2'd2;
    wire [10:0] ea_addr = {4'b0001, kind, full ? (q1[7] ? 4'd7 : 4'd13) : code, 1'b0};
    wire [10:0] xent = ent + (is5 ? 11'd4 : 11'd6);
    // Trace (stage A1). tpa: the instruction dispatched last is traced (T at
    // its dispatch; the instructions that write SR refetch, so that is T at
    // its start). The dispatch after it is the trace exception's, and takes
    // no word. If that instruction redirects (a taken Bcc is dispatched
    // past), the redirect puts tpa back from tr_run, the same flag kept
    // beside IR. Interrupts are stage A2: irq_pend is not used yet.
    reg tpa, tr_p, tr_run;
    reg [30:0] opc1;          // the last real instruction's address + 2
    wire exc = tpa;
    wire [10:0] daddr = exc ? A_TRC : bad_i ? A_ILL : bad_p ? A_PRIV :
                       to_sr ? ent + 11'd6 :
                       t_ea ? ea_addr :
                       (is_var & v_reg) ? ent + {9'b0, code[0], 1'b0} :
                       (is_var & v_imm) ? ent + 11'd4 :
                       (is5 & (code != 4'd0)) ? ent + 11'd2 :
                       (dea == 4'd4) ? ent + (d6 ? {4'b0, q0[5:0], 1'b0} : {7'b0, q0[5:3], 1'b0}) :
                       ent;
    wire [1:0] n_take = exc ? 2'd0 : 2'd1 + ((t_ea | (dea == 4'd6) | (is_var & v_imm)) ? elen : len);
    wire s_now = ((is_var & v_reg) | (is5 & (code == 4'd0)) | (dea == 4'd0) | lea_dn) ? dq[`D_SINGLE] :
                 (is_var & v_imm) ? dq[`D_ISINGLE] :
                 (dea == 4'd4) ? (dq[`D_SINGLE] & (q0[5:3] == 3'd0) & ~d6) :
                 (dea == 4'd7) ? one : 1'b0;
    assign disp_short = disp_now & (qcnt < n_take);

    // the EA of the instruction that is running (SEQ_EA, q = 3)
    wire [3:0] code_i = code_f(ir[5:0]);
    // MOVE with a memory source: the destination's extension words are
    // taken in the micro-op after the dispatch (aq, into dx) and become
    // ext when the EA routine's last micro-op is done (xq; xw: that is its
    // second). So the head of the queue is the next opcode in time for an
    // early dispatch, and no micro-op is spent on those words.
    reg [1:0]  aq;
    reg [31:0] dx;
    reg        xq_p, xw_p, xq_r, xw_r;
    wire [1:0] q_uop = (mir[`U_Q] == 2'd3) ? elen_f(code_i, isz) : mir[`U_Q];
    assign qeff = (aq != 2'd0) ? aq : q_uop;
    assign take = disp ? n_take : (run ? qeff : 2'd0);

    // ---- next microcode address ------------------------------------
    wire [10:0] upc1 = upc + 11'd1;
    reg [10:0] ua;
    always @* begin
        if (rst) ua = 11'd0;
        else if (ill) ua = ab_priv ? A_PRIV : A_ILL;
        else if (disp_now) ua = daddr;
        else if (n1 == N_EA) ua = xaddr;
        else if (n1 == N_X) ua = rs0;
        else case (seq)
            `SEQ_JUMP: ua = nxt;
            `SEQ_DSP3: ua = nxt + {7'b0, ir[2:0], 1'b0};
            `SEQ_RET: ua = rs0;
            `SEQ_EA: ua = {4'b0001, mir[54:53], code_i, 1'b0};
            `SEQ_JCC: ua = cond_u ? nxt : upc1;
            default: ua = upc1;
        endcase
    end

    always @(posedge clk) if (ce) begin
        dq <= dec[qn0[15:6]];
        if (seq_ce | rst) rom_q <= rom[ua];

        if (rst | redirect | flush | (run & ill)) mir <= {`UW{1'b0}};
        else if (seq_ce) mir <= rom_q;

        if (rst) begin
            flush <= 1'b0; disp_d <= 1'b0; upc <= 11'd0; ea_pend <= 1'b0;
            n1 <= N_NONE; n2 <= N_NONE; n3 <= N_NONE;
        end else begin
            if (redirect) flush <= 1'b1;
            else if (disp) flush <= 1'b0;
            if (seq_ce) begin
                upc <= ua;
                disp_d <= disp & ~redirect;
            end
            if (redirect | (run & ill)) begin
                n1 <= N_NONE; n2 <= N_NONE; n3 <= N_NONE; ea_pend <= 1'b0;
            end else if (disp) begin
                n1 <= N_NONE; n2 <= N_NONE; n3 <= N_NONE; ea_pend <= 1'b0;
                if (exc | bad) ;
                else if (t_ea) begin
                    if (is_var) begin
                        rs0 <= xent;
                        if (one) begin n1 <= N_X; if (dq[`D_XSINGLE]) n2 <= N_DISP; end
                        else begin ea_pend <= 1'b1; p_xs <= dq[`D_XSINGLE]; end
                    end else if (s_now) n1 <= N_DISP;
                end else if (t_pre) begin
                    xaddr <= ea_addr; rs0 <= xent; n1 <= N_EA;
                    if (is5) begin
                        if (one) begin n2 <= N_X; if (dq[`D_XSINGLE]) n3 <= N_DISP; end
                        else begin ea_pend <= 1'b1; p_xs <= dq[`D_XSINGLE]; end
                    end
                end else if (s_now) n1 <= N_DISP;
            end else if (seq_ce) begin
                n1 <= n2; n2 <= n3; n3 <= N_NONE;
                if (n1 == N_NONE) begin
                    if (seq == `SEQ_EA) begin
                        rs0 <= nxt; ea_pend <= 1'b0;
                        if (one_f(code_i)) n1 <= N_X;
                    end else if (seq == `SEQ_RET && ea_pend) begin
                        ea_pend <= 1'b0;
                        if (p_xs) n1 <= N_DISP;
                    end
                end
            end
        end

        if (run) begin
            if (misc == `M_LC_B) lc <= b_lo;
            else if (misc == `M_LC_K) lc <= mir[80:75];
            else if (misc == `M_SHR) lc <= sh_n;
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
    reg        an_p;
    always @(posedge clk) if (ce) begin
        if (disp) begin
            ir_p <= q0; ext_p <= {q1, q2}; ipc_p <= exc ? opc1 : pc + 31'd1;
            if (~exc) opc1 <= pc + 31'd1;
            tr_p <= ~exc & ~bad & trace;
            fn_p <= dq[`D_FN]; cc_p <= dq[`D_CC]; mf_p <= dq[`D_MF]; sz_p <= hsz;
            an_p <= (|q0[5:3]) & ~dq[`D_FDN];
            xq_p <= t_ea & is_var & (len != 2'd0); xw_p <= ~one;
        end
        if (rst | redirect | (run & ill)) aq <= 2'd0;
        else if (disp) aq <= (t_ea & is_var) ? len : 2'd0;
        else if (run & (aq != 2'd0)) begin aq <= 2'd0; dx <= {q0, q1}; end

        if (rst | redirect | (run & ill)) xq_r <= 1'b0;
        else if (seq_ce & disp_d) begin xq_r <= xq_p; xw_r <= xw_p; end
        else if (run) begin
            if (xw_r) xw_r <= 1'b0; else xq_r <= 1'b0;
        end

        if (rst) tpa <= 1'b0;
        else if (redirect) tpa <= tr_run;
        else if (disp) tpa <= ~exc & ~bad & trace;
        if (rst | (run & (misc == `M_NOTRC))) tr_run <= 1'b0;
        else if (seq_ce & disp_d) tr_run <= tr_p;

        if (seq_ce & disp_d) begin
            ir <= ir_p; ir_an <= an_p; isz <= sz_p;
            dr_fn <= fn_p; dr_cc <= cc_p; dr_mf <= mf_p;
            ext <= ext_p; ipc <= ipc_p; xw <= ext_p[31:16];
        end else if (run & xq_r & ~xw_r) ext <= dx;
        else if (run & (q_uop != 2'd0)) begin
            ext <= {q0, q1}; ipc <= pc;         // d16(PC) counts from its own word
        end
    end
endmodule
