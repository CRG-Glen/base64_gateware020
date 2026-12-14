// Register file: 32 x 32 in LUT RAM, two read ports, one write port with
// three write enables ([7:0], [15:8], [31:16]). ARCH.md 3.1.
// Two copies (one per read port) of two banks of 16.
module cc_ram16 #(parameter W = 8) (
    input              clk,
    input              we,
    input      [3:0]   wa,
    input      [W-1:0] wd,
    input      [3:0]   ra,
    output     [W-1:0] rd
);
    reg [W-1:0] m [0:15];
    integer k;
    initial for (k = 0; k < 16; k = k + 1) m[k] = {W{1'b0}};
    always @(posedge clk) if (we) m[wa] <= wd;
    assign rd = m[ra];
endmodule

module cc_ram16x32 (
    input         clk,
    input  [2:0]  we,      // {[31:16], [15:8], [7:0]}
    input  [3:0]  wa,
    input  [31:0] wd,
    input  [3:0]  ra,
    output [31:0] rd
);
    cc_ram16 #(8)  b0 (clk, we[0], wa, wd[7:0],   ra, rd[7:0]);
    cc_ram16 #(8)  b1 (clk, we[1], wa, wd[15:8],  ra, rd[15:8]);
    cc_ram16 #(16) b2 (clk, we[2], wa, wd[31:16], ra, rd[31:16]);
endmodule

module cc_regfile (
    input         clk,
    input  [4:0]  aa,
    input  [4:0]  ab,
    input  [4:0]  wa,
    input  [2:0]  we,
    input  [31:0] wd,
    output [31:0] qa,
    output [31:0] qb
);
    wire [2:0] we0 = we & {3{~wa[4]}};
    wire [2:0] we1 = we & {3{ wa[4]}};
    wire [31:0] a0, a1, b0, b1;
    cc_ram16x32 ra0 (clk, we0, wa[3:0], wd, aa[3:0], a0);
    cc_ram16x32 ra1 (clk, we1, wa[3:0], wd, aa[3:0], a1);
    cc_ram16x32 rb0 (clk, we0, wa[3:0], wd, ab[3:0], b0);
    cc_ram16x32 rb1 (clk, we1, wa[3:0], wd, ab[3:0], b1);
    assign qa = aa[4] ? a1 : a0;
    assign qb = ab[4] ? b1 : b0;
endmodule
