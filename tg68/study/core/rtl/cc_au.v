// Address unit: base + offset. ARCH.md 3.3. Combinational.
module cc_au (
    input  [1:0]  aub,
    input  [3:0]  auo,
    input  [1:0]  ksz,       // the size constant: the micro-op's memory size
    input  [31:0] qa,
    input  [31:0] qb,
    input  [30:0] ipc,
    input  [31:0] ar,
    input  [31:0] din,
    input  [31:0] ext,
    input  [15:0] xw,        // the instruction's second word (a full-format extension word)
    input  [15:0] ir,
    output [31:0] au
);
    reg [31:0] base, off;
    always @* case (aub)
        2'd0: base = qa;
        2'd1: base = {ipc, 1'b0};
        2'd2: base = ar;
        default: base = 32'b0;
    endcase

    wire [31:0] szk = {29'b0, ksz == 2'd2, ksz == 2'd1, ksz == 2'd0};
    wire [31:0] xi  = ext[27] ? qb : {{16{qb[15]}}, qb[15:0]};
    wire [31:0] xs  = xi << ext[26:25];
    wire [31:0] xj  = xw[11] ? qb : {{16{qb[15]}}, qb[15:0]};
    wire [31:0] xt  = xj << xw[10:9];
    // Bcc / BSR: the displacement is in the opcode, or a word, or a long
    wire [31:0] bd  = (ir[7:0] == 8'h00) ? {{16{ext[31]}}, ext[31:16]} :
                      (ir[7:0] == 8'hFF) ? ext : {{24{ir[7]}}, ir[7:0]};
    always @* case (auo)
        4'd0: off = 32'b0;
        4'd1: off = szk;
        4'd2: off = -szk;
        4'd3: off = {{16{ext[31]}}, ext[31:16]};
        4'd4: off = ext;
        4'd5: off = {{24{ext[23]}}, ext[23:16]};
        4'd6: off = xs;
        4'd7: off = din;
        4'd8: off = {{24{ir[7]}}, ir[7:0]};
        4'd9: off = 32'd2;
        4'd10: off = bd;
        4'd11: off = xt;
        default: off = 32'b0;
    endcase
    assign au = base + off;
endmodule
