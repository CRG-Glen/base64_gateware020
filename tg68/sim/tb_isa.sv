// Testbench for the differential instruction test (step 26a): tg68_bus +
// the TG68K kernel on a flat 4 MB memory with a fixed DTACK, running
// isa_test.s (made by gen_isa.py) to its done marker. Then it writes the
// result area to isa_out.hex and the kernel steps of every case to
// isa_steps.txt. run.sh isa compares isa_out.hex with isa_ref.hex
// (isa_cmp.py).
//
// The program tells the bench where it is: a write to $3FFFF8 starts case
// n (the long written), a write of $600DC0DE to $3FFFF0 is the end.
`timescale 1ns/1ps
module tb;
    reg clk = 0;
    always #5.875 clk = ~clk;          // 85.1 MHz

    reg        ext_reset = 1;
    wire       ASn, eRWn, UDSn, LDSn, BGn, oRESETn, oHALTEDn, stalled;
    wire       FC2, FC1, FC0;
    wire [31:1] a;
    wire [15:0] dout;
    reg  [15:0] din = 16'hFFFF;
    reg         dtackn = 1;
    wire [2:0]  fc = {FC2, FC1, FC0};

    // the whole memory is cacheable, as fast RAM is on the board
    wire [31:1] ea;
    reg icw = 1'b0;
    always @(posedge clk) icw <= 1'b1;
    tg68_bus dut (
        .clk(clk), .enPhi1(1'b0), .enPhi2(1'b0), .HALTn(1'b1), .brspec_en(1'b1),
        .extReset(ext_reset), .pwrUp(1'b0), .cyc_idle(),
        .oRESETn(oRESETn), .oHALTEDn(oHALTEDn), .E(), .VPAn(1'b1), .VMAn(),
        .ASn(ASn), .eRWn(eRWn), .LDSn(LDSn), .UDSn(UDSn),
        .FC2(FC2), .FC1(FC1), .FC0(FC0),
        .DTACKn(dtackn), .BERRn(1'b1), .BRn(1'b1), .BGn(BGn), .BGACKn(1'b1),
        .IPL2n(1'b1), .IPL1n(1'b1), .IPL0n(1'b1),
        .iEdb(din), .icache_win(icw), .icache_win_k(1'b1), .eab_early(ea),
        .oEdb(dout), .eab(a), .stalled(stalled));

    localparam integer MW = 1 << 21;   // 2M words = 4 MB
    reg [15:0] mem [0:MW-1];
    integer i;
    initial begin
        for (i = 0; i < MW; i = i + 1) mem[i] = 16'h0000;
        $readmemh("isa.mem", mem);
    end
    wire [31:0] byte_a = {a, 1'b0};

    // ---- slave: DTACK 2 clocks after the strobes, the same every cycle ----
    integer errors = 0, cycles = 0;
    integer lat = 0;
    reg [1:0] sst = 0;
    integer cas = -1, n_case = 0;
    reg done = 0;
    reg [15:0] wl_hi = 0;
    reg [31:0] cas_next = 0;
    reg        cas_go = 0;
    always @(posedge clk) begin
        case (sst)
        0: if (!ASn) begin lat <= 2; sst <= 1; cycles = cycles + 1; end
        1: if (lat > 0) lat <= lat - 1;
           else if (!UDSn || !LDSn) begin
               if (fc == 3'b111) begin
                   $display("ERROR %0t: interrupt acknowledge (none was raised)", $time);
                   errors = errors + 1; din <= 16'h0018;
               end else if (byte_a >= 32'h00400000) begin
                   $display("ERROR %0t case %0d: %s outside the 4 MB at %h", $time, cas, eRWn ? "read" : "write", byte_a);
                   errors = errors + 1; din <= 16'hFFFF;
               end else if (eRWn) din <= mem[byte_a[21:1]];
               else begin
                   if (!UDSn) mem[byte_a[21:1]][15:8] <= dout[15:8];
                   if (!LDSn) mem[byte_a[21:1]][7:0]  <= dout[7:0];
                   if (byte_a == 32'h003FFFF8) wl_hi <= dout;
                   if (byte_a == 32'h003FFFFA) begin cas_next <= {wl_hi, dout}; cas_go <= 1'b1; end
                   if (byte_a == 32'h003FFFF2 && dout == 16'hC0DE) done <= 1'b1;
               end
               dtackn <= 1'b0;
               sst <= 2;
           end
        2: if (ASn) begin dtackn <= 1'b1; din <= 16'hFFFF; sst <= 0; end
        endcase
    end

    // step 26b: in bra1 of a speculative branch, the target the kernel
    // fetched (br_tgt, from TG68_PC at the decode) must be the one the
    // original path computes there (tmp_TG68_PC + the displacement)
    integer br_chk = 0, br_bad = 0;
`ifndef ISA_V21     // (VLFLAGS=-DISA_V21 for a core without change 6, e.g. making the reference)
    always @(posedge clk) if (dut.k_clkena && dut.core.cpu.brspec) begin
        br_chk = br_chk + 1;
        if (dut.core.cpu.br_tgt !== dut.core.cpu.tmp_tg68_pc + {{24{dut.core.cpu.opcode[7]}}, dut.core.cpu.opcode[7:0]}) begin
            if (br_bad < 10) $display("FAIL case %0d: branch target %h, the original path's %h", cas, dut.core.cpu.br_tgt,
                                      dut.core.cpu.tmp_tg68_pc + {{24{dut.core.cpu.opcode[7]}}, dut.core.cpu.opcode[7:0]});
            br_bad = br_bad + 1;
        end
    end
`endif
`ifdef EA2CHK
    // step 38 (measuring, on the unchanged core): in the last address step
    // of lea / pea / jsr / jmp (ld_nn 2, ld_dAn1 4, ld_AnXn2 6 with
    // set(get_ea_now) and ea_only), the effective address computed there
    // from that step's values must equal the next step's address
    integer e2_n [0:7], e2_bad [0:7]; reg e2_pend = 0; reg [31:0] e2_c = 0; reg [6:0] e2_ms = 0; reg [15:0] e2_op = 0;
    initial for (i = 0; i < 8; i = i + 1) begin e2_n[i] = 0; e2_bad[i] = 0; end
    always @(negedge clk) if (dut.k_clkena) begin
        if (e2_pend) begin
            e2_n[e2_ms] = e2_n[e2_ms] + 1;
            if (dut.core.cpu.addr !== e2_c) begin
                if (e2_bad[e2_ms] < 8 || e2_op[15:8] != 8'h48) $display("EA2 case %0d op %h ms %0d: early %h, next step %h", cas, e2_op, e2_ms, e2_c, dut.core.cpu.addr);
                e2_bad[e2_ms] = e2_bad[e2_ms] + 1;
            end
        end
        e2_ms = dut.core.cpu.micro_state; e2_op = dut.core.cpu.opcode;
        e2_pend = (e2_ms == 2 || e2_ms == 4 || e2_ms == 6) && dut.core.cpu.set[62] && dut.core.cpu.ea_only
                  && (!dut.core.cpu.exec[73] || dut.core.cpu.long_done);   // the last step of a two-word abs.l
        if (e2_ms == 2) e2_c = dut.core.cpu.last_data_read;
        else if (dut.core.cpu.exec[22]) e2_c = dut.core.cpu.ea_data + dut.core.cpu.memaddr_a;
        else if (e2_ms == 4) e2_c = (dut.core.cpu.suppress_base ? 32'd0 : dut.core.cpu.reg_qa) + dut.core.cpu.memaddr_a;
        else e2_c = (dut.core.cpu.suppress_base ? 32'd0 : dut.core.cpu.reg_qb) + dut.core.cpu.memaddr_a;
    end
    final for (i = 0; i < 8; i = i + 1) if (e2_n[i] != 0) $display("EA2 ms %0d: %0d checked, %0d differ", i, e2_n[i], e2_bad[i]);
`endif
`ifdef MOVEMCHK
    // step 38 (measuring, on the core before change 14): for movem (An),
    // (An)+, -(An), the values movem1 has (the address ALU's sum and An on
    // the first read port) against what the no-bus movem2 after it
    // produces: the first transfer's address, and for -(An) the An - size
    // the 68020 writes there
    reg mv_p = 0, mv_q = 0; reg [31:0] mv_sum = 0, mv_alu = 0, mv_qa = 0; reg [15:0] mv_op = 0;
    integer mv_n = 0, mv_bad = 0;
    always @(negedge clk) if (dut.k_clkena) begin
        if (mv_q) begin             // the first transfer step
            mv_n = mv_n + 1;
            if (mv_op[5:3] == 3'b100 ? (dut.core.cpu.addr !== mv_sum || dut.core.cpu.reg_qa !== mv_alu)
                                     : (dut.core.cpu.addr !== mv_qa)) begin
                if (mv_bad < 10) $display("MV case %0d op %h: movem1 sum %h alu %h qa %h; first transfer at %h, An %h",
                                          cas, mv_op, mv_sum, mv_alu, mv_qa, dut.core.cpu.addr, dut.core.cpu.reg_qa);
                mv_bad = mv_bad + 1;
            end
        end
        mv_q = mv_p && dut.core.cpu.micro_state == 27;   // after the no-bus movem2
        mv_p = 0;
        if (dut.core.cpu.micro_state == 26 && dut.core.cpu.sndopc != 0) begin
            mv_p = 1; mv_op = dut.core.cpu.opcode; mv_sum = dut.core.cpu.addsub_q; mv_alu = dut.core.cpu.aluout; mv_qa = dut.core.cpu.reg_qa;
        end else if (mv_q && dut.core.cpu.state != 2'b01) mv_q = 0;
    end
    final $display("MV movem1 checked %0d, %0d differ", mv_n, mv_bad);
`endif
    // ---- kernel steps per case ----------------------------------------
    integer steps = 0, case_steps = 0, clocks = 0;
    integer stp [0:16383];
    initial for (i = 0; i < 16384; i = i + 1) stp[i] = 0;
    always @(posedge clk) begin
        clocks = clocks + 1;
        if (dut.k_clkena) begin steps = steps + 1; case_steps = case_steps + 1; end
        if (cas_go) begin
            cas_go <= 1'b0;
            if (cas >= 0 && cas < 16384) stp[cas] = case_steps;
            cas = cas_next; case_steps = 0; n_case = n_case + 1;
        end
    end

    // ---- run -----------------------------------------------------------
    integer fd, k;
    initial begin
        repeat (100) @(posedge clk);
        ext_reset = 0;
        for (k = 0; k < 60000000 && !done; k = k + 1) @(posedge clk);
        if (!done) begin $display("FAIL: no done marker (last case %0d, a=%h, q=%0d)", cas, byte_a, dut.q); errors = errors + 1; end
        // the end marker is case n (= the number of cases): the result area
        // is n blocks of 200 bytes (100 words) from $200000
        n_case = cas;
        fd = $fopen("isa_out.hex", "w");
        for (k = 32'h200000 >> 1; k < (32'h200000 >> 1) + n_case * 100; k = k + 1) $fwrite(fd, "%h\n", mem[k]);
        $fclose(fd);
        fd = $fopen("isa_steps.txt", "w");
        for (k = 0; k < n_case && k < 16384; k = k + 1) $fwrite(fd, "%0d %0d\n", k, stp[k]);
        $fclose(fd);
        $display("cases %0d, kernel steps %0d, clocks %0d, bus cycles %0d", n_case, steps, clocks, cycles);
        if (stalled) begin $display("FAIL stall flag set"); errors = errors + 1; end
        $display("speculative branches %0d, target differs from the original path %0d", br_chk, br_bad);
        if (br_bad) errors = errors + 1;
        if (errors == 0) $display("RAN"); else $display("FAILED with %0d errors", errors);
        $finish;
    end
endmodule
