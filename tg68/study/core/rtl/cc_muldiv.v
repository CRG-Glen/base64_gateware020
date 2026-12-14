// Multiplier (four 16 x 16 products in DSPs, registered operands and
// products, a registered 64-bit sum) and the radix-2 divider's 64-bit
// remainder/quotient register, which steps on the ALU adder. ARCH.md 3.5.
module cc_muldiv (
    input         clk,
    input         run,
    input         mul_ld,
    input         sgn,       // the product's high half is of signed operands
    input         dqh_ld,
    input         dql_ld,
    input         div_step,
    input  [31:0] a,
    input  [31:0] b,
    input  [31:0] res,
    input  [32:0] sum,       // ALU adder: diva - divisor
    output [31:0] mul_lo,
    output [31:0] mul_hi,
    output [31:0] mul_w,
    output [31:0] diva,
    output [31:0] dq_lo,
    output [31:0] dq_hi
);
    reg [31:0] ma, mb;
    reg [31:0] pll, plh, phl, phh;
    reg [63:0] p;
    always @(posedge clk) if (run) begin
        if (mul_ld) begin ma <= a; mb <= b; end
        pll <= ma[15:0]  * mb[15:0];
        plh <= ma[15:0]  * mb[31:16];
        phl <= ma[31:16] * mb[15:0];
        phh <= ma[31:16] * mb[31:16];
        p   <= {phh, pll} + {15'b0, {1'b0, plh} + {1'b0, phl}, 16'b0};
    end
    assign mul_lo = p[31:0];
    assign mul_hi = p[63:32] - ((sgn & ma[31]) ? mb : 32'b0) - ((sgn & mb[31]) ? ma : 32'b0);
    assign mul_w  = pll;

    reg [63:0] dq;
    wire nb = sum[32] | dq[63];          // no borrow: the subtraction fits
    always @(posedge clk) if (run) begin
        if (div_step)
            dq <= nb ? {sum[31:0], dq[30:0], 1'b1} : {dq[62:0], 1'b0};
        else begin
            if (dqh_ld) dq[63:32] <= res;
            if (dql_ld) dq[31:0]  <= res;
        end
    end
    assign diva  = dq[62:31];
    assign dq_lo = dq[31:0];
    assign dq_hi = dq[63:32];
endmodule
