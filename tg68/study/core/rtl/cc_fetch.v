// Fetch unit: a three-word queue, the head address (pc) and the fetch
// address. ARCH.md 3.6.
// Port: f_addr is the address the instruction cache latches on this edge
// (combinational: the next fetch address, or the address unit on a
// redirect); f_data and f_valid (0, 1 or 2 words) answer the address given
// in the previous clock.
module cc_fetch (
    input         clk,
    input         rst,
    input         run,
    input         redirect,
    input  [31:0] au,
    input  [1:0]  take,       // words consumed this clock (0 to 3)
    input  [31:0] f_data,
    input  [1:0]  f_valid,
    output [30:0] f_addr,
    output [15:0] q0,
    output [15:0] q1,
    output [15:0] q2,
    output [15:0] qn0,        // q0 after this edge (the decode ROM's address)
    output reg [1:0] qcnt,
    output reg    q_full,
    output reg [30:0] pc
);
    reg [15:0] q [0:2];
    reg [30:0] fa;
    assign q0 = q[0]; assign q1 = q[1]; assign q2 = q[2];

    // accept what fits the space the queue had at the start of the clock
    wire [1:0] space = 2'd3 - qcnt;
    wire [1:0] acc = (f_valid < space) ? f_valid : space;
    wire [30:0] fa_n = fa + {29'b0, acc};
    assign f_addr = redirect ? au[31:1] : fa_n;

    // the queue's words followed by the incoming ones, then drop `take`
    wire [15:0] in0 = f_data[31:16], in1 = f_data[15:0];
    reg [15:0] cat [0:5];
    integer i, j;
    always @* begin
        for (i = 0; i < 6; i = i + 1) cat[i] = 16'b0;
        for (i = 0; i < 3; i = i + 1) cat[i] = q[i];
        case (qcnt)
            2'd0: begin cat[0] = in0; cat[1] = in1; end
            2'd1: begin cat[1] = in0; cat[2] = in1; end
            2'd2: begin cat[2] = in0; end
            default: ;
        endcase
    end
    wire [1:0] cnt_n = qcnt - take + acc;
    wire [1:0] tk = run ? take : 2'd0;
    assign qn0 = cat[tk];

    always @(posedge clk) begin
        if (rst) begin
            qcnt <= 2'd0; q_full <= 1'b0;
        end else if (redirect) begin
            qcnt <= 2'd0; q_full <= 1'b0;
            fa <= au[31:1]; pc <= au[31:1];
        end else begin
            fa <= fa_n;
            for (j = 0; j < 3; j = j + 1) q[j] <= cat[j + tk];
            if (run) begin
                qcnt <= cnt_n; q_full <= cnt_n == 2'd3;
                pc <= pc + {29'b0, take};
            end else begin
                qcnt <= qcnt + acc; q_full <= (qcnt + acc) == 2'd3;
            end
        end
    end
endmodule
