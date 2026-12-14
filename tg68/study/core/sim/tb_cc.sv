// Test bench for the compact core study (phase 3): cc_core on a plain
// memory model with a set latency, running a program to its done marker.
//
//   +img=<file>   the program, 16-bit words in hex, loaded at 0
//   +dlat=<n>     data port: clocks from the request to the answer (default 1)
//   +flat=<n>     fetch port: the same (default 1)
//   +out=<file>   ISA test: the result blocks, as tb_isa.sv writes them
//   +oph          print "OPH opcode 0 clocks" per instruction between the
//                 markers (sim/ophist.py reads that)
//   +trace        every instruction's address and opcode
// -DUOP1T builds the one-clock micro-op (for comparison only).
//
// Memory: 4 MB at 0 and 1 MB at $08000000. The fetch port returns two
// words from an even word address and one from an odd one (the caches
// hold aligned pairs). The data port answers after dlat clocks; an access
// that crosses its aligned pair takes twice as long.
// Markers (as the benches in tg68/sim use them): a long written to
// $3FFFF8 is the ISA test's case number; a byte to $8F00 starts (1) and
// stops (2) the timed part; a word to $08010000 is bench op's marker;
// $600DC0DE to $3FFFF0 or $8FF0 ends the run.
`timescale 1ns/1ps
module tb;
    reg clk = 0;
    always #5.875 clk = ~clk;
    reg rst = 1;

    wire        ce;
    wire [30:0] f_addr;
    wire [31:0] f_data, d_addr, d_wdata, d_rdata;
    wire [1:0]  f_valid, d_size;
    wire        d_req, d_we, d_done, sup;
    wire [3:0]  cacr;

`ifdef UOP1T
    localparam UOP2T = 0;
`else
    localparam UOP2T = 1;
`endif
    cc_core #(.UOP2T(UOP2T)) dut (
        .clk(clk), .rst(rst), .ce(ce),
        .f_addr(f_addr), .f_data(f_data), .f_valid(f_valid),
        .d_addr(d_addr), .d_wdata(d_wdata), .d_req(d_req), .d_we(d_we),
        .d_size(d_size), .d_rdata(d_rdata), .d_done(d_done),
        .ipl(3'b000), .cacr(cacr), .sup(sup));

    // ---- memory ------------------------------------------------------
    localparam integer W0 = 1 << 21, W1 = 1 << 19;
    reg [15:0] m0 [0:W0-1];
    reg [15:0] m1 [0:W1-1];
    integer errors = 0, n_bad = 0;
    function [15:0] rdw(input [30:0] wa);
        if (wa[30:21] == 10'b0) rdw = m0[wa[20:0]];
        else if (wa[30:19] == 12'h080) rdw = m1[wa[18:0]];
        else rdw = 16'h4AFC;
    endfunction
    function [7:0] rdb(input [31:0] a);
        reg [15:0] w;
        begin w = rdw(a[31:1]); rdb = a[0] ? w[7:0] : w[15:8]; end
    endfunction
    task wrb(input [31:0] a, input [7:0] v);
        if (a[31:22] == 10'b0) begin
            if (a[0]) m0[a[21:1]][7:0] = v; else m0[a[21:1]][15:8] = v;
        end else if (a[31:20] == 12'h080) begin
            if (a[0]) m1[a[19:1]][7:0] = v; else m1[a[19:1]][15:8] = v;
        end else begin
            if (n_bad < 10) $display("ERROR %0t: write outside the memory at %h", $time, a);
            n_bad = n_bad + 1;
        end
    endtask

    integer dlat = 1, flat = 1;
    reg [1023:0] img, outf;
    reg oph = 0, trace = 0;
    integer i;
    initial begin
        for (i = 0; i < W0; i = i + 1) m0[i] = 16'h0000;
        for (i = 0; i < W1; i = i + 1) m1[i] = 16'h0000;
        if (!$value$plusargs("img=%s", img)) begin $display("no +img"); $finish; end
        $readmemh(img, m0);
        void'($value$plusargs("dlat=%d", dlat));
        void'($value$plusargs("flat=%d", flat));
        oph = $test$plusargs("oph"); trace = $test$plusargs("trace"); showill = $test$plusargs("showill");
    end

    // ---- fetch port --------------------------------------------------
    reg [30:0] fq = 31'h7FFFFFFF;
    integer fcnt = 0;
    always @(posedge clk) begin
        if (ce && f_addr != fq) begin fq <= f_addr; fcnt <= 0; end
        else if (fcnt < 1000) fcnt <= fcnt + 1;
    end
    assign f_valid = (fcnt >= flat - 1) ? (fq[0] ? 2'd1 : 2'd2) : 2'd0;
    assign f_data = {rdw(fq), rdw(fq + 31'd1)};

    // ---- data port ---------------------------------------------------
    integer dcnt = 0;
    wire [2:0] nb = (d_size == 2'd0) ? 3'd1 : (d_size == 2'd1) ? 3'd2 : 3'd4;
    wire       two = ({1'b0, d_addr[1:0]} + nb) > 3'd4;
    assign d_done = d_req && dcnt >= (two ? 2 * dlat : dlat) - 1;
    assign d_rdata = {rdb(d_addr), rdb(d_addr + 32'd1), rdb(d_addr + 32'd2), rdb(d_addr + 32'd3)};

    integer n_illd = 0; reg showill = 0;
    integer cas = -1, clocks = 0, n_ins = 0, n_uop = 0, n_redir = 0, n_ill = 0;
    integer t0c = 0, t0i = 0, t0u = 0, t1c = 0, t1i = 0, t1u = 0, n_rd = 0, n_wr = 0;
    reg done = 0, timed = 0;
    integer cck [0:16383], cin [0:16383];
    integer c_ck = 0, c_in = 0;
    initial for (i = 0; i < 16384; i = i + 1) begin cck[i] = 0; cin[i] = 0; end
    always @(posedge clk) begin
        if (!d_req || (ce && d_done)) dcnt <= 0; else dcnt <= dcnt + 1;
        if (ce && d_req && d_done) begin
            if (trace) $display("  %s%0d %h %h", d_we ? "W" : "R", d_size, d_addr, d_we ? d_wdata : d_rdata);
            if (d_we) begin
                n_wr = n_wr + 1;
                wrb(d_addr, d_wdata[31:24]);
                if (d_size != 2'd0) wrb(d_addr + 32'd1, d_wdata[23:16]);
                if (d_size == 2'd2) begin wrb(d_addr + 32'd2, d_wdata[15:8]); wrb(d_addr + 32'd3, d_wdata[7:0]); end
                if (d_addr == 32'h003FFFF8) begin
                    if (cas >= 0 && cas < 16384) begin cck[cas] = c_ck; cin[cas] = c_in; end
                    cas = d_wdata; c_ck = 0; c_in = 0;
                end
                if ((d_addr == 32'h003FFFF0 || d_addr == 32'h00008FF0) && d_wdata == 32'h600DC0DE) done <= 1'b1;
                if (d_addr == 32'h00008F00 && d_size == 2'd0) begin
                    if (d_wdata[31:24] == 8'd1) begin timed <= 1'b1; t0c = clocks; t0i = n_ins; t0u = n_uop; end
                    if (d_wdata[31:24] == 8'd2) begin timed <= 1'b0; t1c = clocks; t1i = n_ins; t1u = n_uop; end
                end
                if (d_addr == 32'h08010000 && d_size == 2'd1) $display("OPMARK %0d %0d %0d", timed, clocks, n_ins);
            end else n_rd = n_rd + 1;
        end
    end

    // ---- counters ----------------------------------------------------
    // An instruction starts where its opcode reaches IR. A dispatch that a
    // redirect throws away never gets there.
    integer oh_ck = 0; reg [15:0] oh_op = 0; reg oh_on = 0;
    wire start = ce & dut.u_seq.seq_ce & dut.u_seq.disp_d & ~dut.redirect & ~dut.ill;
    always @(posedge clk) if (!rst) begin
        clocks = clocks + 1; c_ck = c_ck + 1; oh_ck = oh_ck + 1;
        if (dut.run) n_uop = n_uop + 1;
        if (dut.redirect) n_redir = n_redir + 1;
        if (dut.ill) n_ill = n_ill + 1;
        if (ce && dut.u_seq.disp && dut.u_seq.daddr == 10'h010 && !dut.redirect) begin
            n_illd = n_illd + 1;        // (may still be thrown away by a redirect in the next micro-op)
            if (showill && n_illd <= 20) $display("ILLEGAL at %h: %h %h (clock %0d)", {dut.pc, 1'b0}, dut.q0, dut.q1, clocks);
        end
        if (start) begin
            n_ins = n_ins + 1; c_in = c_in + 1;
            if (trace) $display("I %0d %h %h", clocks, {dut.u_seq.ipc_p, 1'b0} - 32'd2, dut.u_seq.ir_p);
            if (oph && timed) begin
                if (oh_on) $display("OPH %h 0 %0d", oh_op, oh_ck);
                oh_on = 1; oh_op = dut.u_seq.ir_p; oh_ck = 0;
            end
        end
    end

    // ---- run ---------------------------------------------------------
    integer fd, k, n_case, maxck = 30000000;
    initial begin
        void'($value$plusargs("max=%d", maxck));
        repeat (20) @(posedge clk);
        rst = 0;
        for (k = 0; k < maxck && !done && n_bad < 5; k = k + 1) @(posedge clk);
        if (!done) begin
            $display("FAIL: no done marker after %0d clocks (case %0d, pc %h, ir %h)", clocks, cas, {dut.pc, 1'b0}, dut.ir);
            errors = errors + 1;
        end
        if ($value$plusargs("out=%s", outf)) begin
            n_case = cas;
            fd = $fopen(outf, "w");
            for (k = 32'h200000 >> 1; k < (32'h200000 >> 1) + n_case * 100; k = k + 1) $fwrite(fd, "%h\n", m0[k]);
            $fclose(fd);
            fd = $fopen({outf, ".clk"}, "w");
            for (k = 0; k < n_case && k < 16384; k = k + 1) $fwrite(fd, "%0d %0d %0d\n", k, cck[k], cin[k]);
            $fclose(fd);
            $display("cases %0d", n_case);
        end
        $display("clocks %0d, instructions %0d (%.3f clocks each), micro-ops %0d (%.3f an instruction), redirects %0d, illegal %0d, reads %0d, writes %0d",
                 clocks, n_ins, 1.0 * clocks / n_ins, n_uop, 1.0 * n_uop / n_ins, n_redir, n_ill, n_rd, n_wr);
        if (t1c > 0) begin
            $display("timed part: %0d instructions, %0d clocks (%.3f each), %0d micro-ops (%.3f each)",
                     t1i - t0i, t1c - t0c, 1.0 * (t1c - t0c) / (t1i - t0i), t1u - t0u, 1.0 * (t1u - t0u) / (t1i - t0i));
            $display("checksums %h %h", {m0[16'h4080], m0[16'h4081]}, {m0[16'h4082], m0[16'h4083]});
        end
        if (n_bad != 0) begin $display("FAIL: %0d writes outside the memory", n_bad); errors = errors + 1; end
        if (errors == 0) $display("RAN"); else $display("FAILED with %0d errors", errors);
        $finish;
    end
endmodule
