// Full-top simulation: base64_tg68_top on a crude Amiga motherboard model.
//   clk_12x 85.13 MHz, clk_7m = /12 (as the ICS570B gives)
//   "Gary": DTACK 2 7M clocks after AS for ROM/RAM; VPA for $BFxxxx (CIA)
//           and for FC=7 (IACK); open-drain /RESET and /HALT with pull-ups
//   ROM $000000-$001FFF (overlay), RAM $008000-$009FFF, CIA reads $A5
`timescale 1ns/1ps
module tb;
    // -DTG68_X16 (VLFLAGS=-DTG68_X16 sh sim/run.sh ...): the 16x build,
    // 113.5 MHz and clk_7m = /16, the SDRAM model at CL3 (the RTL takes its
    // 16x settings from the same define)
`ifdef TG68_X16
    localparam integer CM = 16;
    reg clk12 = 0;
    always #4.405 clk12 = ~clk12;
`else
    localparam integer CM = 12;
    reg clk12 = 0;
    always #5.873 clk12 = ~clk12;
`endif
    reg [3:0] div = 0;
    reg clk7_0 = 0;
    always @(posedge clk12) begin
        div <= (div == CM - 1) ? 0 : div + 1;
        if (div == 0)      clk7_0 <= 1;
        if (div == CM / 2) clk7_0 <= 0;
    end
`ifdef CAL_TEST
    // step 13: 7M edges 0-0.4 ns late at random, with the clock delayed in
    // clkgen.v, to test the 7M capture calibration
    reg clk7 = 0;
    always @(clk7_0) begin
        #($urandom_range(0, 400) * 0.001);
        clk7 = clk7_0;
    end
`elsif CAL_DRIFT
    // step 14: 7M edges 0.05-0.45 ns late; clkgen.v delays the clock by
    // 0.25 ns from 300 us on (drift onto the rising-edge sample)
    reg clk7 = 0;
    always @(clk7_0) begin
        #($urandom_range(50, 450) * 0.001);
        clk7 = clk7_0;
    end
`elsif SLIP_TEST
    // step 37: bursts of 7M edges one 12x clock late (1, 3, 8, 15 rising
    // edges), then late for good: the aligner must ride out the bursts and
    // re-lock exactly once on the permanent shift
    reg  clk7 = 0;
    reg  slip_sh = 1'b0;
    integer slip_burst_n = 0;
    always @(clk7_0) clk7 <= #(slip_sh ? 11.746 : 0.0) clk7_0;
    task slip_burst(input integer k);
        integer i;
        begin
            @(posedge clk7_0); #1; slip_sh = 1'b1;
            for (i = 0; i < k; i = i + 1) @(posedge clk7_0);
            #1; slip_sh = 1'b0;
            slip_burst_n = slip_burst_n + 1;
        end
    endtask
    integer slip_seen = 0, slip_max_seen = 0;
    initial begin
        wait (dut.pwrup_done && dut.ph_locked);
        #20000; slip_burst(1);
        #20000; slip_burst(3);
        #20000; slip_burst(8);
        #20000; slip_burst(15);
        #20000;
        slip_max_seen = dut.slip_max;
        slip_seen = dut.ph_slip;
        $display("step 37: after bursts of 1, 3, 8, 15 late edges: slip %0d, longest run %0d", slip_seen, slip_max_seen);
        @(posedge clk7_0); #1; slip_sh = 1'b1;     // for good
    end
`else
    wire clk7 = clk7_0;
`endif

    wire [23:1] a;
    wire [15:0] d;
    wire as_n, uds_n, lds_n, rw, vma_n, e, bg_n;
    wire [2:0] fc;
    reg  dtack_n = 1, vpa_n = 1;
    reg  [2:0] ipl_n = 3'b111;
    wire reset_n, halt_n;
    pullup (reset_n);
    pullup (halt_n);
    wire led_r, led_g, led_b, cfgout_n;

    reg  [15:0] mb_q = 16'hFFFF;
    reg         mb_drive = 0;
    assign d = mb_drive ? mb_q : 16'bz;

    base64_tg68_top #(
        .PWRUP_BIT(12), .CAL_EDGES(64), .COLD_RETRY(1'b0), .FORCE_RETRY_MS(0),
`ifdef SDTEST
        .PASSIVE_EN(1'b0), .ENABLE_SD(1'b1),
`else
        .PASSIVE_EN(1'b0), .ENABLE_SD(1'b0),
`endif
`ifdef FASTMEM
        .ENABLE_FASTMEM(1'b1)
`else
        .ENABLE_FASTMEM(1'b0)
`endif
    ) dut (
        .clk_7m(clk7), .clk_12x(clk12),
        .cpu_a(a), .cpu_d(d), .cpu_as_n(as_n), .cpu_uds_n(uds_n),
        .cpu_lds_n(lds_n), .cpu_rw(rw), .cpu_fc(fc), .cpu_vma_n(vma_n),
        .cpu_e(e), .cpu_bg_n(bg_n), .cpu_dtack_n(dtack_n), .cpu_vpa_n(vpa_n),
        .cpu_berr_n(1'b1), .cpu_br_n(1'b1), .cpu_bgack_n(1'b1),
        .cpu_ipl_n(ipl_n), .cpu_reset_n(reset_n), .cpu_halt_n(halt_n),
        .cfgin_n(1'b0), .cfgout_n(cfgout_n),
        .cbt_oe_d0_7_n(), .cbt_oe_d8_15_n(), .cbt_oe_ctl_hi_n(),
        .cbt_oe_a8_17_n(), .cbt_oe_a1_7_n(),
        .sdram_a(sa), .sdram_ba(sba), .sdram_dq(sdq), .sdram_dqm(sdqm), .sdram_clk(sclk),
        .sdram_cke(scke), .sdram_ras_n(sras), .sdram_cas_n(scas), .sdram_we_n(swe),
        .sdram_cs_n(scs), .sd_clk(), .sd_cmd(sd_cmd_w), .sd_d(sd_d_w),
        .led_r(led_r), .led_g(led_g), .led_b(led_b));

    // SD pins: MOSI looped back to MISO, so every byte shifted out is
    // shifted back in (the SD test checks the whole SPI data path)
    wire sd_cmd_w; wire [3:0] sd_d_w;
    assign sd_d_w[0] = sd_cmd_w;
    wire [12:0] sa; wire [1:0] sba, sdqm; wire [15:0] sdq;
    wire sclk, scke, sras, scas, swe, scs;
`ifdef FASTMEM
    sdram_model_checked #(.CAS_LAT(CM == 16 ? 3 : 2), .ADDR_BITS(24)) u_sdram (
        .clk(sclk), .a(sa), .ba(sba), .dq(sdq), .dqm(sdqm),
        .cke(scke), .cs_n(scs), .ras_n(sras), .cas_n(scas), .we_n(swe));
`endif
    reg [15:0] rom [0:4095];
    reg [15:0] ram [0:4095];
    integer i;
    initial begin
        `ifdef MEMBENCH
        $readmemh("rom_mem.mem", rom);
`elsif FASTMEM
        $readmemh("rom_top_fm.mem", rom);
`else
        $readmemh("rom_top.mem", rom);
`endif
        for (i = 0; i < 4096; i = i + 1) ram[i] = 0;
    end
    wire [23:0] ba = {a, 1'b0};
    // the tb's chip RAM, $8000-$9FFF, and its mirror at $108000: an A500+'s
    // 1 MB of chip RAM shows twice in $000000-$1FFFFF (step 17 writes
    // through the mirror)
    wire chipram = (ba[23:21] == 3'd0) && (ba[19:0] >= 20'h08000) && (ba[19:0] < 20'h0A000);

    // ---- Gary, on the 7M grid -------------------------------------------
    integer cycles = 0, iacks = 0, cia = 0, errors = 0, unmapped = 0, romf = 0;
    // shortest request -> ack time on the direct port, in clocks
    integer dp_t = 0, dp_min = 99; reg dp_prev = 0;
    always @(posedge dut.clk) begin
        dp_prev <= dut.cpu.dp_req_i;
        if (dut.cpu.dp_req_i && !dp_prev) dp_t = 0; else dp_t = dp_t + 1;
        if (dut.cpu.dp_ack && dut.cpu.dp_busy && dp_t < dp_min) dp_min = dp_t;
    end
    // step 32: an early SDRAM request (dp_req_e, without the copy register)
    // relies on saddr_r holding its value from the edge before (so the
    // controller's command registers see a 2-clock-old address and its
    // pre_* decision the final one) and on the kernel's address being
    // final at saddr_r 2 clocks after the kernel moved (check_timing class
    // R): the request edge is >= 3 clocks after the kernel moved
    reg [23:0] e_saq = 0; integer e_km = 0, e_n = 0, e_bad = 0;
`ifdef FASTMEM
    always @(posedge dut.clk) begin
        // (checked before e_km is updated: e_km counts the edges since the
        // kernel last moved, up to the request's edge; a posted write's own
        // step on that edge comes after)
        if (dut.cpu.dp_req_e && !dut.cpu.extReset) begin
            e_n = e_n + 1;
            if (dut.g_fastmem.u_fastmem.saddr_r !== e_saq || e_km < 3) begin
                e_bad = e_bad + 1;
                if (e_bad <= 5) $display("FAIL early SDRAM request: saddr_r %h (was %h), %0d clocks after the kernel moved",
                                         dut.g_fastmem.u_fastmem.saddr_r, e_saq, e_km);
            end
        end
        if (dut.cpu.k_clkena) e_km = 0; else e_km = e_km + 1;
        e_saq = dut.g_fastmem.u_fastmem.saddr_r;
    end
`endif
    final if (e_n) $display("early SDRAM requests %0d", e_n);
    // data-cache hits (CCMP on a data read that hits)
    integer dc_hits = 0;
    always @(posedge dut.clk) begin
        if (dut.cpu.q == 4'd8 && !dut.cpu.cyc_fetch && dut.cpu.cc_hit) dc_hits = dc_hits + 1;
        if (dut.cpu.dp_step) dc_hits = dc_hits + 1;   // step 27: a predicted read is a data-cache hit too
    end
    // ---- cache-hit oracle (tg68_bus EARLY LOOKUP) ---------------------------
    // A cache hit hands the CPU the word the RAMs read on the edge into
    // DECIDE, before the tag compare. Every hit, in every test (benches
    // included), is checked against what the CPU last wrote to that word: a
    // shadow copy records every CPU write, byte lane by byte lane. Words the
    // CPU never wrote (ROM, untouched RAM) have no shadow and are not checked.
    // The shadow is dropped when MapROM switches, which changes what the ROM
    // addresses return.
    integer hit_chk = 0, hit_bad = 0;
    integer long_hits = 0;               // pair hits (32-bit data path)
    integer wr_pairs = 0;                // pair writes (32-bit SDRAM)
    integer hit_4f00 = 0;                // pair hits at 0x08004F00 (step 9)
    integer ipair_hit = 0, ipair_rd = 0; // instruction-stream pairs (step 10)
    integer chip_ihit = 0;               // instruction-cache hits on chip RAM (step 11)
    integer n_posted = 0;                // buffered chip writes (steps 11, 12)
    integer wb_max = 0;                  // most entries ever in the buffer
    always @(posedge dut.clk) begin
        if (dut.wb_acc) n_posted = n_posted + 1;
        if (dut.wb_cnt > wb_max) wb_max = dut.wb_cnt;
    end
    // step 12 ordering: the program writes four words to $8E90-$8E96 and
    // then reads a CIA register; by the time that read reaches the
    // motherboard, all four writes must be in chip RAM
    integer ord_chk = 0, ord_bad = 0;
    always @(negedge as_n) if (ba[23:16] == 8'hBF && ram[12'h748] == 16'h1111) begin
        ord_chk = ord_chk + 1;
        if (ram[12'h749] !== 16'h2222 || ram[12'h74A] !== 16'h3333 || ram[12'h74B] !== 16'h4444) begin
            ord_bad = ord_bad + 1;
            $display("FAIL: CIA cycle ran before the buffered chip writes: %h %h %h %h",
                     ram[12'h748], ram[12'h749], ram[12'h74A], ram[12'h74B]);
        end
    end
    reg     hp_f = 0;
    // k_long_ack and k_din_sel feed the kernel and are classed adapter ->
    // kernel (2 clocks) by check_timing.py: neither may change in the clock
    // just before the kernel samples (the clkena clock).
    reg clw3_armed = 1'b0;   // kernel change 5 check (below)
    integer ks_cyc = 0, ks_chg = -10, ks_bad = 0; reg ks_la = 0, ks_ds = 0, ks_hs = 0, ks_dd = 0;
    reg [31:1] ks_fac = 0; reg ks_ps = 0; reg [15:0] ks_fp = 0; integer ks_fchg = -10; reg fpp = 0; integer fp_chk = 0;   // step 15: fetch predictor
    reg [15:0] ks_q1 = 0, ks_q2 = 0; integer ks_qchg = -10, dp_chk = 0; reg dpp = 0, dpp_pair = 0, lap_q = 0, law_q = 0, s2_q = 0, sgo_q = 0, am_q = 0;
    reg [15:0] ks_ef = 0; reg ks_es = 0, efp = 0, efm_q = 0, efk_q = 0, s1_q = 0; reg [31:1] efp_a = 0, efa_q = 0; integer ks_echg = -10, ef_chk = 0;   // step 31
    reg [31:1] dpp_a = 0;   // step 27
    integer rd_pairs = 0;                // pair reads from the SDRAM (step 9)
    integer n_clw = 0;                   // steps with clkena_lw (kernel change 2)
    always @(posedge dut.clk) begin
        ks_cyc = ks_cyc + 1;
        if (dut.cpu.k_lack !== ks_la || dut.cpu.k_din_sel !== ks_ds || dut.cpu.k_din_hsel !== ks_hs || dut.cpu.k_din_dsel !== ks_dd || dut.cpu.k_din_psel !== ks_ps) ks_chg = ks_cyc;
        // step 15: the predicted word must be 2 clocks old when the kernel
        // samples it, and equal to what the CPU last wrote there
        if (dut.cpu.k_din_fp !== ks_fp) ks_fchg = ks_cyc;
        ks_ps = dut.cpu.k_din_psel; ks_fp = dut.cpu.k_din_fp;
        if (fpp && !dut.cpu.k_clkena) begin
            $display("FAIL predicted fetch in DECIDE not followed by a kernel step");
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        if (dut.cpu.k_clkena && fpp) begin
            fp_chk = fp_chk + 1;
            if (ks_cyc - ks_fchg < 2 || dut.cpu.k_dat !== dut.cpu.k_din_fp) begin
                $display("FAIL predicted fetch: word changed %0d clocks before the kernel sampled it, data_in %h, predicted %h", ks_cyc - ks_fchg, dut.cpu.k_dat, dut.cpu.k_din_fp);
                ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
            end
            chk_word(dut.cpu.k_addr[31:1], dut.cpu.k_dat);
            if (dut.cpu.k_addr[31:1] >= 31'h4000 && dut.cpu.k_addr[31:1] < 31'h5000) chip_ihit = chip_ihit + 1;
        end
        // fp_ac (the compare copy of the predicted address) is classed a
        // 2-clock source: it must never have just changed while fp_v is set
        if (dut.cpu.fp_ac !== ks_fac && dut.cpu.fp_v) begin
            $display("FAIL fp_ac changed on the edge into a clock with fp_v set");
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        ks_fac = dut.cpu.fp_ac;
        // cnt_ok is cnt >= STEP-1 as a register (step 15)
        if (!dut.cpu.extReset && dut.cpu.q != 4'd0 && dut.cpu.cnt_ok !== (dut.cpu.cnt >= 3)) begin
            $display("FAIL cnt_ok %b with cnt %0d (q %0d)", dut.cpu.cnt_ok, dut.cpu.cnt, dut.cpu.q);
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        fpp = (dut.cpu.q == 4'd1) && !dut.cpu.internal_step && dut.cpu.fp_hit && !dut.cpu.extReset;
        // step 31: an early fetch steps on the next clock, its word at least
        // 2 clocks old and equal to the CPU's last write there; ef_rsel is
        // a copy of fp_s1 (the early read is in the clock after the step)
        if (dut.cpu.k_din_ef !== ks_ef || dut.cpu.k_din_esel !== ks_es) ks_echg = ks_cyc;
        ks_ef = dut.cpu.k_din_ef; ks_es = dut.cpu.k_din_esel;
        if (efp && !dut.cpu.k_clkena) begin
            $display("FAIL early fetch in DECIDE not followed by a kernel step");
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        if (dut.cpu.k_clkena && efp) begin
            ef_chk = ef_chk + 1;
            // (loaded on the T3 edge, sampled at T5: the 2 clocks of the adapter ->
            // kernel class, as k_din_ce and the T3 ack registers; the tb sees a
            // change one clock after its edge, so 1 here is 2 clocks)
            if (ks_cyc - ks_echg < 1 || dut.cpu.k_dat !== dut.cpu.k_din_ef) begin
                $display("FAIL early fetch: word changed %0d clocks before the kernel sampled it, data_in %h, early %h", ks_cyc - ks_echg, dut.cpu.k_dat, dut.cpu.k_din_ef);
                ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
            end
            chk_word(efp_a, dut.cpu.k_dat);
        end
        efp = (dut.cpu.q == 4'd1) && !dut.cpu.internal_step && dut.cpu.k_bs == 2'b00 && dut.cpu.ef_hit0 && !dut.cpu.fp_hit0
              && dut.cpu.bus_free && dut.cpu.cnt_ok && !dut.cpu.extReset;
        efp_a = dut.cpu.k_addr[31:1];
        if (!dut.cpu.extReset && dut.cpu.ef_rsel !== dut.cpu.fp_s1 && ks_cyc > 2) begin
            $display("FAIL ef_rsel %b, fp_s1 %b", dut.cpu.ef_rsel, dut.cpu.fp_s1);
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        // ef_a / ef_t (1T from the kernel's register) load only on the fp_s1
        // edge; ef_am (2T, class R) only on the fp_s2 edge
        // (step 34: ef_ok too, the fold of ef_hit0's terms, class R)
        if ((dut.cpu.ef_a !== efa_q && !s1_q) || (dut.cpu.ef_am !== efm_q && !s2_q)
            || (dut.cpu.ef_ok !== efk_q && !s2_q)) begin
            $display("FAIL ef_a / ef_am / ef_ok moved on another edge");
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        efa_q = dut.cpu.ef_a; efm_q = dut.cpu.ef_am; efk_q = dut.cpu.ef_ok; s1_q = dut.cpu.fp_s1;
        // step 27: a predicted data read steps the kernel on the next clock,
        // its words (and a pair's long_ack) at least 2 clocks old, both
        // words equal to what the CPU last wrote there
        if (dut.cpu.k_din_q1 !== ks_q1 || dut.cpu.k_din_q2 !== ks_q2) ks_qchg = ks_cyc;
        ks_q1 = dut.cpu.k_din_q1; ks_q2 = dut.cpu.k_din_q2;
        if (dpp && !dut.cpu.k_clkena) begin
            $display("FAIL predicted data read in DECIDE not followed by a kernel step");
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        if (dut.cpu.k_clkena && dpp) begin
            dp_chk = dp_chk + 1;
            if (ks_cyc - ks_qchg < 2 || dut.cpu.k_lack !== dpp_pair) begin
                $display("FAIL predicted data read at %h: words changed %0d clocks before the kernel sampled them (long_ack %b)", {dpp_a, 1'b0}, ks_cyc - ks_qchg, dut.cpu.k_lack);
                ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
            end
            if (dpp_pair) begin chk_word(dpp_a, dut.cpu.k_din_hmux); chk_word(dpp_a + 31'd1, dut.cpu.k_dat); end
            else chk_word(dpp_a, dut.cpu.k_dat);
        end
        dpp = dut.cpu.dp_step; dpp_pair = dut.cpu.k_long_ack_p; dpp_a = dut.cpu.k_addr[31:1];
        // check_timing.py gives kernel -> k_long_ack_p two clocks: it may only
        // rise on the fp_s2 edge (2 clocks after the kernel's registers moved)
        if (!s2_q && ((dut.cpu.k_long_ack_p && !lap_q) || (dut.cpu.k_long_ack_w && !law_q) || (dut.cpu.dp_sgo && !sgo_q) || dut.cpu.dp_am !== am_q)) begin
            $display("FAIL a T3 register (k_long_ack_p %b, k_long_ack_w %b, dp_sgo %b, dp_am %b) moved on an edge other than fp_s2",
                     dut.cpu.k_long_ack_p, dut.cpu.k_long_ack_w, dut.cpu.dp_sgo, dut.cpu.dp_am);
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        lap_q = dut.cpu.k_long_ack_p; law_q = dut.cpu.k_long_ack_w; s2_q = dut.cpu.fp_s2; sgo_q = dut.cpu.dp_sgo; am_q = dut.cpu.dp_am;
        ks_la = dut.cpu.k_lack; ks_ds = dut.cpu.k_din_sel; ks_hs = dut.cpu.k_din_hsel; ks_dd = dut.cpu.k_din_dsel;
        // The kernel's l1 <= long_ack (Base64 change, was long_ack AND cand)
        // relies on this: long_ack only ever answers an offered pair.
        if (dut.cpu.k_lack && !dut.cpu.k_long_cand) begin
            $display("FAIL long_ack high without long_cand");
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        if (dut.cpu.dec_r !== (dut.cpu.q == 4'd1)) begin
            $display("FAIL dec_r out of step with q (q=%0d dec_r=%b)", dut.cpu.q, dut.cpu.dec_r);
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        // tick_rq is tick_r as a register (posted chip writes): always equal
        if (dut.tick_rq !== dut.tick_r) begin
            $display("FAIL tick_rq %b, tick_r %b", dut.tick_rq, dut.tick_r);
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        // k_clkena_lw3 too (kernel change 5), from the first edge on (it
        // powers on at 1 so that yosys keeps it a separate register)
        if (clw3_armed && dut.cpu.k_clkena_lw3 !== dut.cpu.k_clkena_lw) begin
            $display("FAIL k_clkena_lw3 %b, k_clkena_lw %b", dut.cpu.k_clkena_lw3, dut.cpu.k_clkena_lw);
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        clw3_armed = 1'b1;
        // k_clkena_lw2 is an identical copy of k_clkena_lw (kernel change 4)
        if (dut.cpu.k_clkena_lw2 !== dut.cpu.k_clkena_lw) begin
            $display("FAIL k_clkena_lw2 %b, k_clkena_lw %b", dut.cpu.k_clkena_lw2, dut.cpu.k_clkena_lw);
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        // k_step is the adapter's copy of k_clkena: always equal
        if (dut.cpu.k_step !== dut.cpu.k_clkena) begin
            $display("FAIL k_step %b, k_clkena %b", dut.cpu.k_step, dut.cpu.k_clkena);
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        // Kernel change 2: the registered clkena_lw must equal what the
        // kernel computed itself, clkena AND (NOT longword OR long_ack), on
        // every clock (kernel outputs read live).
        if (dut.cpu.k_clkena_lw !== (dut.cpu.k_clkena && (!dut.cpu.k_longword || dut.cpu.k_lack))) begin
            $display("FAIL k_clkena_lw %b, kernel formula %b", dut.cpu.k_clkena_lw,
                     dut.cpu.k_clkena && (!dut.cpu.k_longword || dut.cpu.k_lack));
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
        if (dut.cpu.k_clkena) n_clw = n_clw + dut.cpu.k_clkena_lw;
        if (dut.cpu.k_clkena && ks_cyc - ks_chg < 1) begin
            $display("FAIL long_ack/k_din_sel changed in the clock before the kernel sampled them");
            ks_bad = ks_bad + 1; hit_bad = hit_bad + 1;
        end
    end
    reg        hp_pend = 0, hp_long = 0; reg [31:1] hp_a = 0;
    reg [17:0] cw_s;
    // chip RAM addresses fold onto one word whatever bit 20 says (the mirror)
    function [31:1] sh_key(input [31:1] wa);
        sh_key = (wa[31:21] == 11'd0) ? {wa[31:21], 1'b0, wa[19:1]} : wa;
    endfunction
    task chk_word(input [31:1] wa0, input [15:0] got);
        reg [31:1] wa;
        wa = sh_key(wa0);
        if (shadow.exists(wa)) begin
            hit_chk = hit_chk + 1;
            cw_s = shadow[wa];
            if ((cw_s[17] && got[15:8] !== cw_s[15:8]) || (cw_s[16] && got[7:0] !== cw_s[7:0])) begin
                $display("FAIL cache hit: stale data at %h: CPU gets %h, last written %h", {wa, 1'b0}, got, cw_s[15:0]);
                hit_bad = hit_bad + 1;
            end
        end
    endtask
    reg [17:0] pb_s; reg [31:1] pb_k;      // {known hi, known lo, data}
    reg [17:0] shadow [int unsigned];
    // step 11: the program asks the tb to rewrite its chip RAM routine
    // behind the CPU, as disk or blitter DMA would (the shadow follows)
    always @(posedge uds_n) if (!rw && ba == 24'h8F10) begin
        ram[12'hC00] = 16'h7803;                  // $9800: moveq #3,%d4
        shadow[31'h4C00] = {2'b11, 16'h7803};
    end
    // step 17: at each CPU write to $8F50 (test_top.s), look at the
    // instruction-cache entries the test is about. Checked when the write
    // cycle starts (cyc_start), so every earlier write's drop has landed and
    // nothing after it has run yet. ic17_fills counts fills of the four
    // words being watched (a fill means the code was not found cached).
    integer ic17_n = 0, ic17_bad = 0, ic17_fills = 0;
    reg [dut.cpu.IC_AW-1:0] ic17_wi = 0;
    function [dut.cpu.TAGW-1:0] ic17_tag(input [31:0] ad);
        reg [dut.cpu.TAGW-4:0] lo;
        begin
            lo = ad[23:0] >> (dut.cpu.IC_AW + 1);
            ic17_tag = {1'b1, ad[31:24] == 8'h08, ad[31:24] == 8'h00, lo};
        end
    endfunction
    task ic17_ent(input [31:0] ad, input want, input integer mk);   // want 1: cached; 0: dropped
        reg [dut.cpu.TAGW-1:0] t;
        begin
            t = ad[1] ? dut.cpu.ic_tag_o[ad[dut.cpu.IC_AW:2]] : dut.cpu.ic_tag_e[ad[dut.cpu.IC_AW:2]];
            ic17_n = ic17_n + 1;
            // (with step 17 off, -DS17_DEFAULT=0, only the drops are checked)
            if (want ? (t !== ic17_tag(ad) && dut.cpu.ICKEEP != 0) : (t === ic17_tag(ad))) begin
                ic17_bad = ic17_bad + 1;
                $display("FAIL step 17 marker %0d: %h %0s in the instruction cache (entry tag %h)",
                         mk, ad, want ? "not" : "still", t);
            end
        end
    endtask
    task ic17_nofill(input integer mk);
        begin
            ic17_n = ic17_n + 1;
            if (ic17_fills != 0 && dut.cpu.ICKEEP != 0) begin
                ic17_bad = ic17_bad + 1;
                $display("FAIL step 17 marker %0d: %0d fills of code that should have stayed cached", mk, ic17_fills);
            end
        end
    endtask
    always @(posedge dut.clk) begin
        if (dut.cpu.ic_we && dut.cpu.ic_wt[dut.cpu.TAGW-1] && !dut.cpu.ic_flush
            && dut.cpu.ic_wa[dut.cpu.IC_AW-1:2] == ic17_wi[dut.cpu.IC_AW-1:2]) ic17_fills = ic17_fills + 1;
        if (dut.cpu.cyc_start && !dut.cpu.eRWn && dut.cpu.a_r == 31'h47A8) begin   // $8F50
            case (dut.cpu.oEdb[15:8])
            8'd1: begin ic17_ent(32'h08005100, 1, 1); ic17_ent(32'h08005102, 1, 1); ic17_ent(32'h08005104, 1, 1);
                        ic17_wi = 32'h08005100 >> 1; ic17_fills = 0; end
            8'd2: ic17_nofill(2);
            8'd3: ic17_ent(32'h08005104, 0, 3);
            8'd4: ic17_ent(32'h08005202, 1, 4);
            8'd5: ic17_ent(32'h08005202, 0, 5);
            8'd6: begin ic17_ent(32'h08009100, 1, 6); ic17_ent(32'h08009102, 1, 6); end
            8'd7: begin ic17_ent(32'h00009100, 1, 7); ic17_ent(32'h00009102, 1, 7); ic17_ent(32'h00009104, 1, 7);
                        ic17_wi = 32'h00009100 >> 1; ic17_fills = 0; end
            8'd8: ic17_nofill(8);
            8'd9: ic17_ent(32'h00009104, 0, 9);
            default: ;
            endcase
        end
    end
`ifdef TG68_PERF
`ifdef FASTMEM   // (the top bench has no fast RAM, so no counters to read)
    // step 18: the performance counters (perf_cnt.v). pc(i) reads counter i.
    function [39:0] pc(input integer i);
        case (i)
        0: pc = dut.g_fastmem.u_perf.gc[0].v;   1: pc = dut.g_fastmem.u_perf.gc[1].v;
        2: pc = dut.g_fastmem.u_perf.gc[2].v;   3: pc = dut.g_fastmem.u_perf.gc[3].v;
        4: pc = dut.g_fastmem.u_perf.gc[4].v;   5: pc = dut.g_fastmem.u_perf.gc[5].v;
        6: pc = dut.g_fastmem.u_perf.gc[6].v;   7: pc = dut.g_fastmem.u_perf.gc[7].v;
        8: pc = dut.g_fastmem.u_perf.gc[8].v;   9: pc = dut.g_fastmem.u_perf.gc[9].v;
        10: pc = dut.g_fastmem.u_perf.gc[10].v; 11: pc = dut.g_fastmem.u_perf.gc[11].v;
        12: pc = dut.g_fastmem.u_perf.gc[12].v; 13: pc = dut.g_fastmem.u_perf.gc[13].v;
        14: pc = dut.g_fastmem.u_perf.gc[14].v; 15: pc = dut.g_fastmem.u_perf.gc[15].v;
        16: pc = dut.g_fastmem.u_perf.gc[16].v; 17: pc = dut.g_fastmem.u_perf.gc[17].v;
        18: pc = dut.g_fastmem.u_perf.gc[18].v; 19: pc = dut.g_fastmem.u_perf.gc[19].v;
        default: pc = 0;
        endcase
    endfunction
    integer pf_bad = 0;
    // hw against the tb's own count of the same event; tol covers the
    // window's edges (the tb counts some events a clock or two before the
    // counter's flag: at CCMP, DWAIT or WAIT rather than at the step)
    task pchk(input integer i, input [255:0] nm, input integer tb, input integer tol);
        integer hw;
        begin
            hw = pc(i);
            if (hw - tb > tol || tb - hw > tol) begin
                pf_bad = pf_bad + 1;
                $display("FAIL perf counter %0d (%0s): %0d, tb counts %0d", i, nm, hw, tb);
            end else
                $display("ok   perf counter %0d (%0s): %0d (tb %0d)", i, nm, hw, tb);
        end
    endtask
`ifdef MEMBENCH
    // The bench programs do not touch the counters: they run exactly in the
    // timed window (forced between edges), and the end compares them with
    // the tb's counters (n_step and friends) and these:
    integer pt_as = 0, pt_drop = 0, pt_fill = 0;
    always @(negedge dut.clk) force dut.g_fastmem.u_perf.run = (t0 > 0 && t1 == 0);
    always @(posedge clk12) if (t0 > 0 && t1 == 0) begin
        if (!dut.cpu.as_i) pt_as = pt_as + 1;
        if (dut.cpu.ic_we && !dut.cpu.ic_flush) begin
            if (dut.cpu.ic_wt[dut.cpu.TAGW-1]) pt_fill = pt_fill + 1;
            else if (ev_old[dut.cpu.TAGW-1]) pt_drop = pt_drop + 1;   // a drop of an entry holding code
        end
    end
`else
`ifdef FASTMEM
    // test_top.s: an Amiga reset at its write to $8F60 (perf_cnt's own
    // input only: a real one would reset the whole board)
    integer pf_rst = 0;
    always @(posedge dut.clk) begin
        if (dut.cpu.cyc_start && !dut.cpu.eRWn && dut.cpu.a_r == 31'h47B0) pf_rst = 4;
        if (pf_rst > 0) begin dut.g_fastmem.u_perf.sim_reset = 1'b1; pf_rst = pf_rst - 1; end
        else dut.g_fastmem.u_perf.sim_reset = 1'b0;
    end
`endif
`endif
`endif
`endif
    reg [3:0]  pb_pq = 0; reg pb_mr = 0;
    always @(posedge dut.clk) begin
        pb_pq <= dut.cpu.q;
        pb_mr <= dut.cpu.mr_active;
        if (dut.cpu.mr_active !== pb_mr) shadow.delete();
        // a write cycle has just been set up (cyc_start): a_r, oEdb and the
        // strobes belong to it. (oEdb and the strobes now load on every
        // DECIDE clock, so only a real cycle start may be recorded.)
        if (dut.cpu.cyc_start && !dut.cpu.eRWn) begin
            pb_k = sh_key(dut.cpu.a_r);
            pb_s = shadow.exists(pb_k) ? shadow[pb_k] : 18'd0;
            if (!dut.cpu.uds_want) begin pb_s[17] = 1'b1; pb_s[15:8] = dut.cpu.oEdb[15:8]; end
            if (!dut.cpu.lds_want) begin pb_s[16] = 1'b1; pb_s[7:0]  = dut.cpu.oEdb[7:0];  end
            shadow[pb_k] = pb_s;
            // a pair write (32-bit SDRAM, step 8) also writes the next word
            if (dut.cpu.k_lack) begin
                shadow[pb_k + 31'd1] = {2'b11, dut.cpu.dp_wdata_lo};
                wr_pairs = wr_pairs + 1;
            end
        end
        // A hit is recorded in CCMP and checked on the clock the kernel
        // samples it (k_clkena): data_in (k_dat), and for a pair hit also
        // data_in_hi (k_din_ce) and long_ack. Checked first, then recorded.
        // A pair read from the SDRAM (step 9: k_long_ack on a read that is
        // not a cache hit, k_din_sel low): both words against the shadow.
        if (dut.cpu.k_clkena && dut.cpu.k_long_ack && dut.cpu.eRWn && !dut.cpu.k_din_sel) begin
            rd_pairs = rd_pairs + 1;
            if (dut.cpu.cyc_fetch) ipair_rd = ipair_rd + 1;
            chk_word(dut.cpu.a_r, dut.cpu.k_din_hmux);
            chk_word(dut.cpu.a_r + 31'd1, dut.cpu.k_dat);
        end
        if (hp_pend && dut.cpu.k_clkena) begin
            hp_pend = 0;
            if (hp_f && hp_a >= 31'h4000 && hp_a < 31'h5000) chip_ihit = chip_ihit + 1;   // tb RAM $8000-$9FFF
            if (dut.cpu.k_long_ack !== hp_long) begin
                $display("FAIL cache hit at %h: long_ack %b, expected %b", {hp_a, 1'b0}, dut.cpu.k_long_ack, hp_long);
                hit_bad = hit_bad + 1;
            end
            if (hp_long) begin
                long_hits = long_hits + 1;
                if (hp_f) ipair_hit = ipair_hit + 1;
                // step 9: the re-read at 0x08004F00 (test_top.s) must be a
                // pair hit, i.e. the pair read filled the second word too
                if (hp_a == 31'h04002780) hit_4f00 = hit_4f00 + 1;
                chk_word(hp_a, dut.cpu.k_din_hmux);
                chk_word(hp_a + 31'd1, dut.cpu.k_dat);
            end else
                chk_word(hp_a, dut.cpu.k_dat);
        end
        if (dut.cpu.q == 4'd8 && (dut.cpu.cc_long || dut.cpu.cc_hit)) begin
            hp_pend = 1; hp_long = dut.cpu.cc_long; hp_a = dut.cpu.a_r; hp_f = dut.cpu.cyc_fetch;
        end
    end
    always @(negedge as_n) if (ba[23:19] == 5'b11111) romf = romf + 1;
    reg [2:0] w = 0;
    reg       busy = 0;
    // Random wait states (0-2 7M clocks per cycle), as DMA contention gives
    // a real Gary, so CPU cycles land at every phase of the 7M grid (a fixed
    // DTACK let the step 11 posted-write data-enable race hide). Not in the
    // throughput benches, which need fixed timing.
    reg [2:0] xw = 0;
    integer   jit_seed = 1;
    always @(posedge clk7) begin
        if (as_n) begin
            dtack_n <= 1; vpa_n <= 1; mb_drive <= 0; busy <= 0; w <= 0;
        end else if (!busy) begin
            busy <= 1; cycles = cycles + 1; w <= 0;
`ifndef MEMBENCH
            xw <= $unsigned($random(jit_seed)) % 3;
`endif
            if (fc == 3'b111) begin vpa_n <= 0; iacks = iacks + 1; end
            else if (ba[23:16] == 8'hBF) begin vpa_n <= 0; cia = cia + 1; end
        end else if (vpa_n) begin
            w <= w + 1;
            if (w == 3'd1 + xw) begin
                if (rw) begin
                    if (ba < 24'h2000 || ba[23:19] == 5'b11111) mb_q <= rom[ba[12:1]];
                    else if (chipram)                          mb_q <= ram[ba[12:1]];
                    else begin mb_q <= 16'hFFFF; unmapped = unmapped + 1;
                        $display("unmapped read %h fc=%0d", ba, fc); end
                    mb_drive <= 1;
                end
                dtack_n <= 0;
            end
        end
        // CIA data while VMA is low and E high
        if (!as_n && !vpa_n && fc != 3'b111 && rw) begin
            mb_q <= 16'hA5A5; mb_drive <= 1;
        end
    end
    // writes land on the DS rising edge, like Agnus
    // ...and the CPU side must be driving the data bus when they do
    integer undriven = 0;
    localparam integer POST_WB = 8;   // the bridge's CHIP_WB
    always @(posedge uds_n or posedge lds_n)
        if (!rw && dut.bus_owned && !dut.rt_d_oe) begin   // (AS may rise on the same edge)
            undriven = undriven + 1;
            if (undriven <= 5) $display("FAIL: write to %h latched with the data bus not driven", ba);
        end
    always @(posedge uds_n) if (!rw && chipram) ram[ba[12:1]][15:8] = d[15:8];
    always @(posedge lds_n) if (!rw && chipram) ram[ba[12:1]][7:0]  = d[7:0];
    always @(posedge uds_n) if (!rw && ba == 24'h8F80) ipl_n = 3'b111;
`ifdef FASTMEM
    // step 13: the turbomem board as if autoconfigured at $EA0000, so the
    // program can use its speed register (+$F00A) for real
    initial begin
        #100;
        force dut.g_fastmem.u_turbomem.configured = 1'b1;
        force dut.g_fastmem.u_turbomem.base = 8'hEA;
    end
    integer n_switch = 0; reg [1:0] cur_d = 0;
    always @(posedge dut.clk) begin
        // (only arrivals at the selected source: between two PLL clocks the
        // switch has a moment with neither on, which cur shows as 12x)
        if (dut.clk_cur != cur_d && dut.clk_cur == dut.clk_sel) begin
            n_switch = n_switch + 1;
            $display("%0t: system clock now %0s", $time,
                     dut.clk_cur == 2'd3 ? "22x" : dut.clk_cur == 2'd2 ? "16x" : dut.clk_cur == 2'd1 ? "20x" : "12x");
        end
        cur_d <= dut.clk_cur;
    end
    // MapROM control, as the turbomem board's $F008 register would set it
    always @(posedge uds_n) if (!rw && ba == 24'h8F40) begin
        if (d[15:8] == 8'd1) force dut.g_fastmem.u_turbomem.mr_ctrl = 2'b01;
        if (d[15:8] == 8'd2) force dut.g_fastmem.u_turbomem.mr_ctrl = 2'b10;
        if (d[15:8] == 8'd3) force dut.g_fastmem.u_turbomem.mr_ctrl = 2'b00;
    end
`endif
    always @(negedge as_n) if (!rw && !chipram && ba[23:16] != 8'hBF) begin
        $display("unmapped write %h", ba); unmapped = unmapped + 1; end

    // step 26c: pair writes at 2 mod 4 (fast RAM)
    integer wp2 = 0;
    always @(posedge dut.clk) if (dut.cpu.k_clkena && dut.cpu.k_lack && dut.cpu.k_bs == 2'b11 && dut.cpu.k_addr[1]) wp2 = wp2 + 1;
`ifndef ISA_V21
    // step 26b: in bra1 of a speculative branch, br_tgt must equal the
    // original path's target (tmp_TG68_PC + displacement), whatever came
    // before the branch (bus cycles, interrupts)
    integer br_chk = 0, br_bad = 0, br_take_n = 0, br_irq = 0;
    always @(posedge dut.clk) if (dut.cpu.k_clkena && dut.cpu.core.cpu.brspec) begin
        br_chk = br_chk + 1;
        if (dut.cpu.core.cpu.br_take) br_take_n = br_take_n + 1;
        if (dut.cpu.core.cpu.br_take && dut.cpu.core.cpu.ipl != 3'b000) br_irq = br_irq + 1;
        if (dut.cpu.core.cpu.br_tgt !== dut.cpu.core.cpu.tmp_tg68_pc + {{24{dut.cpu.core.cpu.opcode[7]}}, dut.cpu.core.cpu.opcode[7:0]}) begin
            if (br_bad < 10) $display("FAIL branch target %h, the original path's %h, at %0t", dut.cpu.core.cpu.br_tgt,
                                      dut.cpu.core.cpu.tmp_tg68_pc + {{24{dut.cpu.core.cpu.opcode[7]}}, dut.cpu.core.cpu.opcode[7:0]}, $time);
            br_bad = br_bad + 1; errors = errors + 1;
        end
    end
    final $display("speculative branches %0d (taken %0d, with an interrupt level up %0d), target differs %0d", br_chk, br_take_n, br_irq, br_bad);
`endif
`ifdef MEMBENCH
    // time between the start/end markers, and per-phase accounting of
    // fast RAM cycles: AS(core) low -> DTACK(core) -> AS high -> next AS
    real t0 = 0, t1 = 0;
    always @(posedge uds_n) if (!rw && ba == 24'h8F00) begin
        if (d[15:8] == 8'd1) t0 = $realtime; else t1 = $realtime;
    end
`ifdef CALLTRACE
    // step 29 (sim only): every step of the first jsr / rts instructions of
    // the timed pass: clocks since the last step, micro state, bus state,
    // address, pair offer / ack
    integer ct_n = 0, ct_last = 0, ct_clk = 0; reg ct_on = 0; reg [15:0] ct_op = 0;
    always @(negedge dut.clk) begin
        ct_clk = ct_clk + 1;
        if (oh_on && dut.cpu.k_clkena) begin
            if (dut.cpu.core.cpu.decodeopc) begin
                ct_op = dut.cpu.core.cpu.opcode;
                ct_on = (ct_n < 12) && ((ct_op[15:6] == 10'b0100111010) || ct_op == 16'h4E75);
                if (ct_on) begin ct_n = ct_n + 1; $display("CT ---- %h", ct_op); end
            end
            if (ct_on) $display("CT %0d clk  ms=%0d bs=%b a=%h nwr=%b cand=%b ack=%b q=%0d",
                                ct_clk - ct_last, dut.cpu.core.cpu.micro_state, dut.cpu.k_bs, dut.cpu.k_addr,
                                dut.cpu.k_nwr, dut.cpu.k_long_cand, dut.cpu.k_lack, dut.cpu.q);
            ct_last = ct_clk;
        end
    end
`endif
`ifdef OPTRACE
    // step 38 (sim only): every step of the first two of each distinct
    // opcode in the timed pass: micro state, bus state (00 fetch, 01 none,
    // 10 read, 11 write), address, pair offer / ack
    integer ot_last = 0, ot_clk = 0; reg ot_on = 0; reg [15:0] ot_op = 0;
    integer ot_seen [0:65535];
    integer ot_i;
    initial for (ot_i = 0; ot_i < 65536; ot_i = ot_i + 1) ot_seen[ot_i] = 0;
    always @(negedge dut.clk) begin
        ot_clk = ot_clk + 1;
        if (oh_on && dut.cpu.k_clkena) begin
            if (dut.cpu.core.cpu.decodeopc) begin
                ot_op = dut.cpu.core.cpu.opcode;
                ot_on = (ot_seen[ot_op] < 2);
                ot_seen[ot_op] = ot_seen[ot_op] + 1;
                if (ot_on) $display("OT ---- %h", ot_op);
            end
            if (ot_on) $display("OT %0d clk ms=%0d bs=%b a=%h nwr=%b cand=%b ack=%b",
                                ot_clk - ot_last, dut.cpu.core.cpu.micro_state, dut.cpu.k_bs, dut.cpu.k_addr,
                                dut.cpu.k_nwr, dut.cpu.k_long_cand, dut.cpu.k_lack);
            ot_last = ot_clk;
        end
    end
`endif
`ifdef JUMPMEAS
    // step 29 (sim only): fetches that took 5 clocks and were not the next
    // word after the last fetch, by the instruction that made them
    integer jm_n[0:7]; integer jm_i; reg [15:0] jm_op = 0; reg [31:1] jm_lf = 0; integer jm_gap = 0, jm_last = 0, jm_clk = 0;
    initial for (jm_i = 0; jm_i < 8; jm_i = jm_i + 1) jm_n[jm_i] = 0;
    function integer jm_kind(input [15:0] op);
        if (op[15:6] == 10'b0100111010) jm_kind = 0;               // jsr
        else if (op[15:6] == 10'b0100111011) jm_kind = 1;          // jmp
        else if (op == 16'h4E75 || op == 16'h4E74 || op == 16'h4E77 || op == 16'h4E73) jm_kind = 2;   // rts rtd rtr rte
        else if (op[15:8] == 8'h61) jm_kind = 3;                   // bsr
        else if (op[15:12] == 4'h6) jm_kind = 4;                   // bra / bcc
        else if (op[15:12] == 4'h5 && op[7:3] == 5'b11001) jm_kind = 5;   // dbcc
        else jm_kind = 6;
    endfunction
    always @(negedge dut.clk) begin
        jm_clk = jm_clk + 1;
        if (dut.cpu.k_clkena) begin
            jm_gap = jm_clk - jm_last; jm_last = jm_clk;
            if (dut.cpu.core.cpu.decodeopc) jm_op = dut.cpu.core.cpu.opcode;
            if (oh_on && dut.cpu.k_bs == 2'b00) begin
                if (jm_gap >= 5 && dut.cpu.k_addr[31:1] != jm_lf + 31'd1 && dut.cpu.k_addr[31:1] != jm_lf + 31'd2)
                    jm_n[jm_kind(jm_op)] = jm_n[jm_kind(jm_op)] + 1;
            end
            if (dut.cpu.k_bs == 2'b00) jm_lf = dut.cpu.k_addr[31:1];
        end
    end
    final $display("JUMPMEAS non-sequential fetches in 5+ clocks: jsr %0d jmp %0d rts/rte %0d bsr %0d bra/bcc %0d dbcc %0d other %0d",
                   jm_n[0], jm_n[1], jm_n[2], jm_n[3], jm_n[4], jm_n[5], jm_n[6]);
`endif
`ifdef EARLYMEAS
    // option B (sim only): is the kernel's memaddr_delta_rega, one clock
    // after the kernel moved (fp_s1), the address its next fetch uses?
    // Counted at every fetch DECIDE (first clock) of the timed pass, split
    // by whether the fetch predictor hit, and by the step's clocks.
    reg [31:0] em_ea = 0; reg em_dec = 0; integer em_last = 0, em_clk = 0, em_gap = 0;
    integer em_seq = 0, em_seq_ok = 0, em_jmp = 0, em_jmp_ok = 0, em_jmp5 = 0, em_jmp5_ok = 0;
    reg em_pend = 0, em_ok = 0, em_fp = 0;
    always @(negedge dut.clk) begin
        em_clk = em_clk + 1;
        if (dut.cpu.fp_s1) em_ea = dut.cpu.core.cpu.memaddr_delta_rega;
        if (oh_on && dut.cpu.q == 4'd1 && !em_dec && dut.cpu.k_bs == 2'b00 && !dut.cpu.internal_step) begin
            em_pend = 1; em_ok = (em_ea[31:1] == dut.cpu.k_addr[31:1]); em_fp = dut.cpu.fp_hit;
        end
        em_dec = (dut.cpu.q == 4'd1);
        if (dut.cpu.k_clkena) begin
            em_gap = em_clk - em_last; em_last = em_clk;
            if (em_pend) begin
                em_pend = 0;
                if (em_fp) begin em_seq = em_seq + 1; if (em_ok) em_seq_ok = em_seq_ok + 1; end
                else begin
                    em_jmp = em_jmp + 1; if (em_ok) em_jmp_ok = em_jmp_ok + 1;
                    if (em_gap == 5) begin em_jmp5 = em_jmp5 + 1; if (em_ok) em_jmp5_ok = em_jmp5_ok + 1; end
                end
            end
        end
    end
    final $display("EARLYMEAS fetches: predicted %0d (early address right %0d); not predicted %0d (right %0d), of them cache hits in 5 clocks %0d (right %0d)",
                   em_seq, em_seq_ok, em_jmp, em_jmp_ok, em_jmp5, em_jmp5_ok);
`endif
`ifdef BNTMEAS
    // step 28 measurement (sim only): for every Bcc.s decode, whether the
    // flags were written on the decode edge (E1), and whether it was taken
    integer bn_n = 0, bn_nt = 0, bn_nt_fw = 0, bn_t = 0, bn_t_fw = 0;
    reg bn_dec = 0, bn_pend = 0, bn_fw = 0; reg [4:0] bn_f0 = 0; reg [15:0] bn_op = 0;
    always @(negedge dut.clk) if (oh_on) begin
        if (bn_dec) begin            // just after the decode edge
            bn_dec = 0; bn_fw = (dut.cpu.core.cpu.flags[4:0] !== bn_f0); bn_pend = 1;
        end
        if (dut.cpu.k_clkena) begin  // a step at the next edge
            if (bn_pend) begin       // the bra1 step: the condition
                bn_pend = 0; bn_n = bn_n + 1;
                if (dut.cpu.core.cpu.exe_condition) begin bn_t = bn_t + 1; if (bn_fw) bn_t_fw = bn_t_fw + 1; end
                else begin bn_nt = bn_nt + 1; if (bn_fw) bn_nt_fw = bn_nt_fw + 1; end
            end
            bn_op = dut.cpu.core.cpu.opcode;
            if (dut.cpu.core.cpu.decodeopc && bn_op[15:12] == 4'h6 && bn_op[11:9] != 3'b000
                && bn_op[7:0] != 8'h00 && bn_op[7:0] != 8'hFF) begin
                bn_dec = 1; bn_f0 = dut.cpu.core.cpu.flags[4:0];
            end
        end
    end
    final $display("BNTMEAS Bcc.s %0d: not taken %0d (flags written at the decode %0d), taken %0d (%0d)", bn_n, bn_nt, bn_nt_fw, bn_t, bn_t_fw);
`endif
`ifdef OPHIST
    // step 26: every instruction of the timed pass, as "OPH opcode steps
    // clocks" (ophist.py groups them): an instruction starts at the kernel
    // step that has decodeOPC set and ends at the next one
    reg [15:0] oh_op = 0; integer oh_st = 0, oh_ck = 0; reg oh_on = 0;
    always @(posedge dut.clk) begin
        if (t0 > 0 && t1 == 0) begin
            oh_ck = oh_ck + 1;
            if (dut.cpu.k_clkena) begin
                if (dut.cpu.core.cpu.decodeopc) begin
                    if (oh_on) $display("OPH %h %0d %0d", oh_op, oh_st, oh_ck - 1);
                    oh_on = 1; oh_op = dut.cpu.core.cpu.opcode; oh_st = 0; oh_ck = 1;
                end
                oh_st = oh_st + 1;
            end
        end
    end
`endif
    integer n_fm = 0; real t_as = 0, sum_as2dt = 0, sum_dt2up = 0, sum_up2as = 0, t_dt = 0, t_up = 0;
    always @(negedge dut.core_as_n) if (t0 > 0 && t1 == 0) begin
        if (t_up > 0) sum_up2as = sum_up2as + ($realtime - t_up);
        t_as = $realtime;
    end
    integer n_rd = 0, n_wr = 0; real s_rd = 0, s_wr = 0;
    integer n_step = 0, n_int = 0, n_hit = 0, n_dir = 0, n_bus = 0, n_clk = 0;
    // stalls (step 12): a fast RAM write waiting in DECIDE for the SDRAM
    // port, a read waiting in CFREE, a Chip RAM write waiting behind a
    // posted one
    integer st_fw = 0, st_fr = 0, st_cw = 0;
    always @(posedge clk12) if (t0 > 0 && t1 == 0) begin
        if (dut.cpu.q == 1 && !dut.cpu.internal_step && !dut.cpu.k_pf_ok && dut.cpu.dp_busy
            && dut.cpu.k_fast && !dut.cpu.k_nwr) st_fw = st_fw + 1;
        if (dut.cpu.q == 11) st_fr = st_fr + 1;
        if (!dut.core_as_n && !dut.core_rw && dut.core_a[23:21] == 3'd0 && !dut.cpu.k_fast
            && !dut.int_win_r && dut.wb_full) st_cw = st_cw + 1;
    end
    always @(posedge clk12) if (t0 > 0 && t1 == 0) begin
        n_clk = n_clk + 1;
        if (dut.cpu.k_clkena) n_step = n_step + 1;
        if (dut.cpu.q == 1 && dut.cpu.internal_step && dut.cpu.cnt >= 3) n_int = n_int + 1;
        if (dut.cpu.q == 8 && dut.cpu.cc_hit) n_hit = n_hit + 1;
        if (dut.cpu.q == 9 && dut.cpu.dp_ack) n_dir = n_dir + 1;
        if (dut.cpu.q == 4 && (!dut.core_dtack_n)) n_bus = n_bus + 1;
    end
    // step 15: what each kernel step was and how long it took (gap = clocks
    // from the previous step). The kernel's outputs still show the cycle
    // being ended in the clock k_clkena is high.
    integer gap = 0, sk_f = 0, sk_f5 = 0, sk_f5seq = 0, sk_f4 = 0, sk_fpair = 0, sk_w = 0, sk_w5 = 0, sk_w4 = 0, sk_wpair = 0,
            sk_r = 0, sk_r5 = 0, sk_rpair = 0, sk_i = 0, sk_i4 = 0;
    reg [31:1] f_next = 0;
    wire sk_fetch = (dut.cpu.k_bs == 2'b00) && !dut.cpu.k_skip;
    always @(posedge clk12) begin
        gap <= dut.cpu.k_clkena ? 1 : gap + 1;
        if (dut.cpu.k_clkena && sk_fetch)
            f_next <= dut.cpu.k_addr[31:1] + (dut.cpu.k_lack ? 31'd2 : 31'd1);
        if (dut.cpu.k_clkena && t0 > 0 && t1 == 0) begin
            if (sk_fetch) begin
                sk_f = sk_f + 1;
                if (dut.cpu.k_lack) sk_fpair = sk_fpair + 1;
                else if (gap == 5) begin
                    sk_f5 = sk_f5 + 1;
                    if (dut.cpu.k_addr[31:1] == f_next) sk_f5seq = sk_f5seq + 1;
                end else if (gap == 4) sk_f4 = sk_f4 + 1;
            end else if (dut.cpu.k_bs == 2'b11) begin
                sk_w = sk_w + 1;
                if (dut.cpu.k_lack) sk_wpair = sk_wpair + 1;
                else if (gap == 5) sk_w5 = sk_w5 + 1;
                else if (gap == 4) sk_w4 = sk_w4 + 1;
            end else if (dut.cpu.k_bs == 2'b10) begin
                sk_r = sk_r + 1;
                if (dut.cpu.k_lack) sk_rpair = sk_rpair + 1;
                else if (gap == 5) sk_r5 = sk_r5 + 1;
            end else begin
                sk_i = sk_i + 1;
                if (gap == 4) sk_i4 = sk_i4 + 1;
            end
        end
    end
    // False evictions: a CPU write drops the instruction-cache entry at its
    // index whatever that entry's tag is. Count the valid entries dropped
    // (ic_drop), those that held another address (ic_fdrop), and the fills
    // that put such an entry back (ic_refill = a fetch miss the drop caused).
    integer ic_drop = 0, ic_fdrop = 0, ic_refill = 0;
    reg                     ev_v [0:(1 << dut.cpu.IC_AW) - 1];
    reg [dut.cpu.TAGW-1:0]  ev_t [0:(1 << dut.cpu.IC_AW) - 1];
    wire [dut.cpu.TAGW-1:0] ev_old = dut.cpu.ic_wa[0] ? dut.cpu.ic_tag_o[dut.cpu.ic_wa[dut.cpu.IC_AW-1:1]]
                                                      : dut.cpu.ic_tag_e[dut.cpu.ic_wa[dut.cpu.IC_AW-1:1]];
    always @(posedge clk12) if (dut.cpu.ic_we && !dut.cpu.ic_flush) begin
        if (!dut.cpu.ic_wt[dut.cpu.TAGW-1]) begin
            if (ev_old[dut.cpu.TAGW-1]) begin
                ic_drop = ic_drop + 1;
                if (ev_old[dut.cpu.TAGW-2:0] != dut.cpu.ic_want[dut.cpu.TAGW-2:0]) begin
                    ic_fdrop = ic_fdrop + 1; ev_v[dut.cpu.ic_wa] = 1'b1; ev_t[dut.cpu.ic_wa] = ev_old;
                end
            end
        end else begin
            if (ev_v[dut.cpu.ic_wa] === 1'b1 && ev_t[dut.cpu.ic_wa] == dut.cpu.ic_wt) ic_refill = ic_refill + 1;
            ev_v[dut.cpu.ic_wa] = 1'b0;
        end
    end
    // bench op: a word write to $08010000 on the kernel's bus is a marker;
    // print the running clock and step counts there (gen_op.py report
    // turns the differences into a cost per instruction)
    integer op_clk = 0, op_stp = 0, op_n = 0;
    always @(posedge clk12) begin
        op_clk <= op_clk + 1;
        if (dut.cpu.k_clkena) begin
            op_stp <= op_stp + 1;
            if (dut.cpu.k_bs == 2'b11 && dut.cpu.k_addr == 32'h08010000) begin
                $display("OPMARK %0d %0d %0d", op_n, op_clk, op_stp);
                op_n <= op_n + 1;
            end
        end
    end
    always @(negedge dut.core_dtack_n) if (t0 > 0 && t1 == 0) begin t_dt = $realtime; sum_as2dt = sum_as2dt + (t_dt - t_as); n_fm = n_fm + 1;
        if (dut.core_a[31:24] == 8'h08) begin
        if (dut.core_rw) begin n_rd = n_rd + 1; s_rd = s_rd + (t_dt - t_as); end else begin n_wr = n_wr + 1; s_wr = s_wr + (t_dt - t_as); end end end
    always @(posedge dut.core_as_n) if (t0 > 0 && t1 == 0 && t_dt > 0) begin t_up = $realtime; sum_dt2up = sum_dt2up + (t_up - t_dt); end
`endif
    function [31:0] rd32(input [23:0] ad);
        rd32 = {ram[ad[12:1]], ram[ad[12:1]+1]};
    endfunction
    // the same, comparing only the bits set in mask
    task checkm(input [23:0] ad, input [31:0] exp, input [31:0] mask, input [8*24-1:0] what);
        if ((rd32(ad) & mask) !== (exp & mask)) begin
            $display("FAIL %-24s @%h = %h, expected %h (mask %h)", what, ad, rd32(ad), exp, mask);
            errors = errors + 1;
        end else $display("ok   %-24s @%h = %h", what, ad, rd32(ad));
    endtask
    task check(input [23:0] ad, input [31:0] exp, input [8*24-1:0] what);
        if (rd32(ad) !== exp) begin
            $display("FAIL %-24s @%h = %h, expected %h", what, ad, rd32(ad), exp);
            errors = errors + 1;
        end else $display("ok   %-24s @%h = %h", what, ad, rd32(ad));
    endtask
    // step 19: the shift/rotate matrix (shift_test.inc). Expected: the b0
    // core's results (bit-by-bit shifter, on hardware since v1.0), the same
    // values as the bus bench; each is the running checksum after a group
    task check_shifts;
        begin
            check(24'h9E00, 32'h34DAAC4B, "shift asl.b");
            check(24'h9E04, 32'h801984C2, "shift asl.w");
            check(24'h9E08, 32'h2795DD4F, "shift asl.l");
            check(24'h9E0C, 32'h2160305B, "shift asr.b");
            check(24'h9E10, 32'h645732EC, "shift asr.w");
            check(24'h9E14, 32'h68A1891E, "shift asr.l");
            check(24'h9E18, 32'h9EC90CBF, "shift lsl.b");
            check(24'h9E1C, 32'h30ACC68E, "shift lsl.w");
            check(24'h9E20, 32'h812AFAEB, "shift lsl.l");
            check(24'h9E24, 32'h0054F7F7, "shift lsr.b");
            check(24'h9E28, 32'h687006D1, "shift lsr.w");
            check(24'h9E2C, 32'h0678AB68, "shift lsr.l");
            check(24'h9E30, 32'h4FBCDB93, "shift rol.b");
            check(24'h9E34, 32'h5445A3AC, "shift rol.w");
            check(24'h9E38, 32'hED594387, "shift rol.l");
            check(24'h9E3C, 32'h397288F0, "shift ror.b");
            check(24'h9E40, 32'hAF902A03, "shift ror.w");
            check(24'h9E44, 32'h6CD2CD6D, "shift ror.l");
            check(24'h9E48, 32'h32549942, "shift roxl.b");
            check(24'h9E4C, 32'h190E0E6A, "shift roxl.w");
            check(24'h9E50, 32'hCD9C12B7, "shift roxl.l");
            check(24'h9E54, 32'h2D3B6C71, "shift roxr.b");
            check(24'h9E58, 32'h7584DB5F, "shift roxr.w");
            check(24'h9E5C, 32'hDD466E69, "shift roxr.l");
            check(24'h9E60, 32'h7A21F495, "shift memory shifts");
        end
    endtask

`ifdef SDTEST
    // the SD board as if autoconfigured at $E90000
    initial begin
        #100;
        force dut.g_sd.u_sd_autoconfig.configured = 1'b1;
        force dut.g_sd.u_sd_autoconfig.base_sd = 8'hE9;
    end
`endif
    reg irq_raised = 0;
    initial begin
        // The core leaves reset after the power-up hold + cold pulse; the
        // interrupt is raised once the test is waiting for it.
        wait (led_b);
        $display("%0t core out of reset", $time);
        for (i = 0; i < 2000000 && rd32(24'h8FF0) != 32'h600DC0DE; i = i + 1) begin
            @(posedge clk12);
`ifdef FASTMEM
            if (rd32(24'h812C) == 32'h0000BEEF && !irq_raised) begin
`else
            if (rd32(24'h811C) == 32'hFFFFFFFF && !irq_raised) begin
`endif
                ipl_n = 3'b100; irq_raised = 1;
            end
        end
`ifdef MEMBENCH
        $display("kernel steps %0d: internal %0d, cache hits %0d, direct %0d, bus %0d; clocks %0d",
                 n_step, n_int, n_hit, n_dir, n_bus, n_clk);
        $display("cache hits checked against the CPU's writes (whole run) %0d, stale %0d; pair hits %0d; pair writes %0d; pair reads %0d; SDRAM violations %0d; clkena_lw steps %0d", hit_chk, hit_bad, long_hits, wr_pairs, rd_pairs, u_sdram.n_err, n_clw);
        if (u_sdram.n_err) errors = errors + 1;
        if (hit_bad) errors = errors + 1;
        $display("steps by kind: fetch %0d (pairs %0d, single in 4 clocks %0d, in 5 clocks %0d of which sequential %0d); write %0d (pairs %0d, single in 4 %0d, in 5 %0d); read %0d (pairs %0d, single in 5 %0d); internal %0d (in 4 clocks %0d)",
                 sk_f, sk_fpair, sk_f4, sk_f5, sk_f5seq, sk_w, sk_wpair, sk_w4, sk_w5, sk_r, sk_rpair, sk_r5, sk_i, sk_i4);
        $display("1 KB: %0.1f us -> %0.2f MB/s; %0d CPU bus cycles", (t1-t0)/1000.0, 1024.0/((t1-t0)/1000.0), n_fm);
        $display("instruction cache (whole run): valid entries dropped by a write %0d, of which held another address %0d; refilled after such a drop %0d",
                 ic_drop, ic_fdrop, ic_refill);
        $display("stall clocks: fast write waits for the port %0d, read waits (CFREE) %0d, chip write waits %0d", st_fw, st_fr, st_cw);
`ifdef TG68_PERF
        // the tb's own counters tick on clk12, so they only describe the
        // system clock at 12x; at 16x / 20x only the clock count is checked,
        // against the window scaled by the multiplier
        if (dut.clk_cur != 2'd0) begin
            pchk(0, "clocks (window, scaled)", (n_clk * (dut.clk_cur == 2'd3 ? 22 : dut.clk_cur == 2'd2 ? 16 : 20)) / 12, 3);
            $display("perf: steps %0d, fetch %0d, predicted %0d (not compared away from 12x)", pc(1), pc(2), pc(3));
        end else begin
        pchk(0, "clocks", n_clk, 2);
        pchk(1, "kernel steps", n_step, 2);
        pchk(2, "fetch steps", sk_f, 2);
        pchk(3, "predicted fetches", sk_f4, 2);
        pchk(4, "icache + dcache hits", n_hit - pc(5), 2);
        pchk(6, "internal steps", sk_i, 2);
        pchk(7, "SDRAM fetches + data reads", n_dir - pc(8), 2);
        pchk(9, "old-route cycles (all six)", n_bus - (pc(10) + pc(11) + pc(12) + pc(13) + pc(14)), 2);
        pchk(15, "old-route clocks", pt_as, 2);
        pchk(16, "chip write waits", st_cw, 2);
        pchk(17, "fast write waits", st_fw, 2);
        pchk(18, "icache drops of code", pt_drop, 2);
        pchk(19, "icache fills", pt_fill, 2);
        end
        $display("perf: dcache hits %0d, SDRAM data reads %0d, old route: fetch chip %0d other %0d, read chip %0d other %0d, write chip %0d other %0d",
                 pc(5), pc(8), pc(9), pc(10), pc(11), pc(12), pc(13), pc(14));
        if (pf_bad) errors = errors + pf_bad;
`endif
        $display("per cycle, in 11.75 ns clocks: AS->DTACK %0.1f, DTACK->AS up %0.1f, AS up->next AS %0.1f",
                 sum_as2dt/n_fm/11.746, sum_dt2up/n_fm/11.746, sum_up2as/n_fm/11.746);
        $display("AS->DTACK reads %0d avg %0.1f clk, writes %0d avg %0.1f clk", n_rd, s_rd/n_rd/11.746, n_wr, s_wr/n_wr/11.746);
`ifdef SDTEST
        check(24'h8100, 32'h00000055, "SD clkdiv 55");
        check(24'h8104, 32'h000000AA, "SD clkdiv AA");
        check(24'h8108, 32'h00000001, "SD slave sel 1");
        check(24'h810C, 32'h00000000, "SD slave sel 0");
        check(24'h8110, 32'h000000AA, "SD clkdiv again");
        check(24'h8114, 32'h00000000, "SPI loopback mismatches");
        check(24'h8118, 32'h00000102, "SPI loopback first word");
        check(24'h811C, 32'h000000F1, "SPI loopback bytes");
`elsif BENCH_C
        // step 21: with FPAIR the instruction-stream pairs come back, and the
        // prediction after one is right (no sequential fetch in 5 clocks).
        // Only with the caches on (bench coff: no predictor) and at 12x (the
        // sk_ counters time steps on clk12)
        if (dut.cpu.ic_on && dut.clk_cur == 2'd0
            && ((dut.cpu.FPAIR != 0) != (sk_fpair > 0) || sk_f5seq != 0)) begin
            $display("FAIL FPAIR %0d: %0d instruction-stream pairs, %0d sequential fetches not predicted", dut.cpu.FPAIR, sk_fpair, sk_f5seq);
            errors = errors + 1;
        end
        // step 20: with WR4 single posted writes step in 4 clocks (at 12x
        // only, as above: at 20x / 22x the sk_ counters are not valid; from
        // step 26c, with most single writes now pairs, it failed there)
        if (dut.clk_cur == 2'd0 && ((dut.cpu.WR4 != 0) != (sk_w4 > 0))) begin
            $display("FAIL WR4 %0d but %0d single writes in 4 clocks", dut.cpu.WR4, sk_w4); errors = errors + 1;
        end
        check(24'h8100, 32'h05364511, "C workload checksum, pass 1");
        check(24'h8104, 32'h61FEF797, "C workload checksum, pass 2");
`elsif BENCH_COPY
        check(24'h8100, 32'h000000FF, "first copied long");
        check(24'h8104, 32'h00000000, "last copied long");
        check(24'h8108, 32'h00000000, "copy mismatches");
`elsif BENCH_CHIP
        check(24'h8100, 32'h000002FD, "last chip long written");
`elsif BENCH_WRCHIP
        check(24'h8100, 32'h000000FF, "last chip long written");
`elsif BENCH_WRFAST
        check(24'h8100, 32'h000000FF, "last fast long written");
`else
        check(24'h8100, 32'h00007F80, "sum");
`endif
        check(24'h8FF0, 32'h600DC0DE, "done marker");
        if (dut.cpu.fp_chk_bad) begin $display("FAIL: %0d predicted fetches differed from the cache's own lookup", dut.cpu.fp_chk_bad); errors = errors + 1; end
        $display("predicted fetches %0d (checked at the kernel's sample clock: %0d)", dut.cpu.fp_hits, fp_chk);
        if (dut.cpu.ef_chk_bad) begin $display("FAIL: %0d early fetches differed from the cache's own lookup", dut.cpu.ef_chk_bad); errors = errors + 1; end
        $display("early fetches %0d (checked at the kernel's sample clock: %0d)", dut.cpu.ef_hits, ef_chk);
        if (dut.cpu.dp_chk_bad) begin $display("FAIL: %0d predicted data reads differed from the cache's own lookup", dut.cpu.dp_chk_bad); errors = errors + 1; end
        $display("predicted data reads %0d single, %0d pairs (checked at the kernel's sample clock: %0d)", dut.cpu.dp_hits1, dut.cpu.dp_hits2, dp_chk);
        if (dut.cpu.cc_bad) begin $display("FAIL: %0d CCMP compares used registered inputs that differ from a_r", dut.cpu.cc_bad); errors = errors + 1; end
        if (dut.cpu.dp_eok_bad) begin $display("FAIL: %0d clocks dp_eok differed from its two terms (step 36)", dut.cpu.dp_eok_bad); errors = errors + 1; end
        if (dut.cpu.ef_ok_bad) begin $display("FAIL: %0d early-fetch hits differ from the unfolded terms (step 34)", dut.cpu.ef_ok_bad); errors = errors + 1; end
        if (dut.cpu.fp_ok_bad) begin $display("FAIL: %0d predicted-fetch hits differ from the unfolded terms (step 34)", dut.cpu.fp_ok_bad); errors = errors + 1; end
        $display("step 34: hits refused by the early cache-on sample: early fetch %0d, predicted fetch %0d", dut.cpu.ef_ok_late, dut.cpu.fp_ok_late);
        if (dut.cpu.iw_ra_bad) begin $display("FAIL: %0d DECIDE cache reads did not use the kernel's address", dut.cpu.iw_ra_bad); errors = errors + 1; end
        if (dut.cpu.iw_skip_bad) begin $display("FAIL: %0d skipped instruction-cache drops left the written address cached", dut.cpu.iw_skip_bad); errors = errors + 1; end
        $display("instruction-cache drops skipped (entry held another address) %0d; forced by a cache write in between %0d", dut.cpu.iw_skips, dut.cpu.iw_forced);
        if (errors) $display("FAILED"); else $display("PASS");
        $finish;
`else
        $display("%0t: MB cycles %0d, IACK %0d, CIA %0d, unmapped %0d, ROM-range cycles %0d", $time, cycles, iacks, cia, unmapped, romf);
        check(24'h8100, 32'h369D0368, "MULU.L");
        check(24'h8104, 32'h00022E09, "DIVU.L");
        check(24'h8108, 32'h0000000F, "BFEXTU");
        check(24'h810C, 32'h369D5ACD, "byte lanes / MOVE.W");
        check(24'h8110, 32'hA1B2C3D4, "misaligned MOVE.L");
        check(24'h8114, 32'h00007777, "TRAP/RTE");
        check(24'h8118, 32'h000000A5, "CIA (VPA/E) read");
        check(24'h811C, 32'hFFFFFFFF, "32-bit null space");
        check(24'h81B4, 32'h00000001, "chip code: from cache");
        check(24'h81B8, 32'h00000002, "chip code: CPU write");
        check(24'h81BC, 32'h00000003, "chip code: CACR CI");
        $display("instruction-cache hits on chip RAM code: %0d", chip_ihit);
        if (chip_ihit < 2) begin $display("FAIL: chip RAM code never came from the cache"); errors = errors + 1; end
        check(24'h81C0, 32'h12341256, "posted writes, order");
        check(24'h81C4, 32'h00000468, "posted writes, all phases");
        check(24'h81CC, 32'h33334444, "write buffer: read after buffered writes");
        check(24'h81D0, 32'h00000024, "write buffer: a burst longer than the buffer");
        $display("posted chip writes: %0d", n_posted);
        if (n_posted < 10) begin $display("FAIL: chip RAM writes were not posted"); errors = errors + 1; end
        $display("write buffer: at most %0d entries; CIA order checks %0d", wb_max, ord_chk);
        if (POST_WB > 1 && wb_max < 2) begin $display("FAIL: the write buffer never held two writes"); errors = errors + 1; end
        if (ord_chk < 1) begin $display("FAIL: the write-order test did not run"); errors = errors + 1; end
        errors = errors + ord_bad;
        if (undriven > 0) begin $display("FAIL: %0d writes latched with the data bus not driven", undriven); errors = errors + 1; end
`ifdef FASTMEM
        check(24'h81C8, 32'h0000005F, "posted writes after fast RAM reads");
`ifdef TG68_X16
        // board-mod build: fixed 16x, the register reads $0010, writes do nothing
        check(24'h81D4, 32'h00000010, "speed: fixed 16x (board mod)");
        check(24'h81D8, 32'h00000010, "speed: write ignored (16)");
        check(24'h81DC, 32'hACF1E135, "speed: memory traffic");
        check(24'h81E0, 32'h00000010, "speed: write ignored (14)");
        check(24'h81E4, 32'hACF1E135, "speed: memory traffic");
        check(24'h81E8, 32'h00000010, "speed: write ignored (12)");
        check(24'h81EC, 32'hACF1E135, "speed: memory traffic");
        check(24'h81F0, 32'h00000010, "speed: unkeyed / invalid writes ignored");
        check(24'h81F4, 32'h00000010, "speed: write ignored (12, rising)");
        check(24'h81F8, 32'h00000010, "speed: write ignored (invalid select)");
        check(24'h81FC, 32'hACF1E135, "speed: memory traffic");
        $display("clock switches: %0d; SDRAM mode loads: %0d", n_switch, u_sdram.n_mrs);
        if (n_switch != 0) begin $display("FAIL: the clock switched in the fixed 16x build"); errors = errors + 1; end
        if (u_sdram.n_mrs != 1) begin $display("FAIL: expected 1 SDRAM mode load"); errors = errors + 1; end
`else
`ifdef CAL_DRIFT
        // step 14: rising chosen at power-up (12x, both clean), then the
        // clock drifts onto it at 300 us: the top level must swap to the
        // falling stream by itself (n_swap). Later calibrations at every
        // speed find the rising one moving and keep the falling one. Bit 15
        // (aligner slip) is not compared: the forced-rising test at 81F4
        // runs on the drifting stream on purpose.
        $display("automatic 7M stream swaps: %0d", dut.n_swap);
        if (dut.n_swap < 1) begin $display("FAIL: the drifting 7M stream was never swapped out"); errors = errors + 1; end
        checkm(24'h81D4, 32'h0000470C, 32'h00007FFF, "speed: 12x after the drift");
        checkm(24'h81D8, 32'h00004710, 32'h00007FFF, "speed: 16x, falling stream");
        checkm(24'h81E0, 32'h00004714, 32'h00007FFF, "speed: 20x, falling stream");   // v2.0
        checkm(24'h8288, 32'h00004716, 32'h00007FFF, "speed: 22x, falling stream");   // exp-22x
        checkm(24'h81E8, 32'h0000470C, 32'h00007FFF, "speed: back to 12x, falling");
        checkm(24'h81F0, 32'h0000470C, 32'h00007FFF, "speed: unkeyed / invalid ignored");
        checkm(24'h81F4, 32'h0000570C, 32'h00007FFF, "speed: 12x, rising forced");
        checkm(24'h81F8, 32'h0000570C, 32'h00007FFF, "speed: invalid select ignored");
        if (dut.smp_r !== 1'b0) begin $display("FAIL: the drifting stream is still in use"); errors = errors + 1; end
`elsif CAL_TEST
        // at 12x the falling sample sits in the 7M jitter: the power-up
        // calibration and each one at 12x must pick the rising stream (bit
        // 12) and report the falling one moving (bit 13); at 14x and 16x
        // both are clean and the falling stream stays
        check(24'h81D4, 32'h0000370C, "speed: 12x at power-on, rising 7M stream");
        check(24'h81D8, 32'h00000710, "speed: 16x, falling stream");
        check(24'h81E0, 32'h00000714, "speed: 20x, falling stream");   // v2.0
        check(24'h8288, 32'h00000716, "speed: 22x, falling stream");   // exp-22x
        check(24'h81E8, 32'h0000370C, "speed: back to 12x, rising stream");
        check(24'h81F0, 32'h0000370C, "speed: unkeyed / invalid writes ignored");
        check(24'h81F4, 32'h0000370C, "speed: 12x, rising forced");
        check(24'h81F8, 32'h0000370C, "speed: invalid sample select ignored");
        if (dut.smp_r !== 1'b1) begin $display("FAIL: the calibration left the jittery stream in use"); errors = errors + 1; end
        if (dut.n_swap != 0) begin $display("FAIL: %0d 7M stream swaps (the stream in use is clean)", dut.n_swap); errors = errors + 1; end
`else
        // step 14: at 12x the rising stream unless it moved more (both are
        // clean here); at 14x and 16x the falling one; no swap ever
        check(24'h81D4, 32'h0000170C, "speed: 12x at power-on, rising");
        check(24'h81D8, 32'h00000710, "speed: 16x");
        check(24'h81E0, 32'h00000714, "speed: 20x");   // v2.0
`ifdef TG68_PLL7M
        // fed from the 7 MHz clock the unused rising sample can report a
        // move at 22x (bit 14), as it does at 16x / 20x on hardware
        checkm(24'h8288, 32'h00000716, 32'h00003FFF, "speed: 22x (7 MHz PLL input)");
`else
        check(24'h8288, 32'h00000716, "speed: 22x");   // exp-22x
`endif
        check(24'h81E8, 32'h0000170C, "speed: back to 12x, rising");
        check(24'h81F0, 32'h0000170C, "speed: unkeyed / invalid writes ignored");
        check(24'h81F4, 32'h0000170C, "speed: 12x, rising 7M stream forced");
        check(24'h81F8, 32'h0000170C, "speed: invalid sample select ignored");
        if (dut.smp_r !== 1'b1) begin $display("FAIL: the calibration left the rising stream at 12x"); errors = errors + 1; end
        if (dut.n_swap != 0) begin $display("FAIL: %0d 7M stream swaps with nothing drifting", dut.n_swap); errors = errors + 1; end
`endif
        check(24'h81DC, 32'hACF1E135, "speed: memory traffic at 16x");
        check(24'h81E4, 32'hACF1E135, "speed: memory traffic at 20x");
        check(24'h8284, 32'hACF1E135, "speed: memory traffic at 22x");   // exp-22x
        check(24'h828C, 32'h00000100, "speed: the 22x PLL locked");
        if (q_bad) begin $display("FAIL: %0d quarter-sample checks (step 35)", q_bad); errors = errors + 1; end
        // step 35: the move counts at +$F010 (read at power-on, 12x). Only
        // without the perf counters (PERF=0, as the real build): with them
        // +$F010 is the perf counter window
`ifndef TG68_PERF
        check(24'h8314, 32'h00000000, "speed: 7M edges / 65536 since the calibration");
`ifdef CAL_DRIFT
        // (the drift onto the stream in use gives real disagreeing runs
        // before the swap: under the re-lock length, no slip)
        if (rd32(24'h8318) > 15) begin $display("FAIL: +$F01A read %0d in CAL_DRIFT, want < 16", rd32(24'h8318)); errors = errors + 1; end
        else $display("ok   +$F01A longest disagreeing run in CAL_DRIFT = %0d", rd32(24'h8318));
`else
        check(24'h8318, 32'h00000000, "speed: no disagreeing 7M run (step 37)");
`endif
`ifdef CAL_TEST
        if (dut.DIAG7M == 0) check(24'h8310, 32'h00000000, "speed: 7M counts off (v2.2)");
        else if (rd32(24'h8310) == 0 || rd32(24'h8310) > 32'hFFFF) begin
            $display("FAIL: +$F010 (falling moves) read %0d at 12x, want > 0 (CAL_TEST jitter)", rd32(24'h8310)); errors = errors + 1;
        end else $display("ok   +$F010 falling moves at power-on = %0d", rd32(24'h8310));
`elsif CAL_DRIFT
`else
        check(24'h8310, 32'h00000000, "speed: no 7M moves at power-on");
`endif
`endif
        if (n_qcal < 5) begin $display("FAIL: only %0d calibrations seen (step 35)", n_qcal); errors = errors + 1; end
        $display("step 35: clkq offsets checked %0d", q_off_n);
        if (q_off_n < 1000) begin $display("FAIL: too few clkq offsets checked"); errors = errors + 1; end
        check(24'h81EC, 32'hACF1E135, "speed: memory traffic at 12x");
        check(24'h81FC, 32'hACF1E135, "speed: memory traffic after a recalibration");
        // step 15: code that overwrites the instruction 0, 1 or 2 words
        // after the store (test_top.s smc0-2). The storing run's result
        // is what the kernel's own prefetch gives (the same with the
        // predictor off, VLFLAGS=-DS15_DEFAULT=0); the run after it must
        // see the new instruction.
        check(24'h8210, 32'h00000005, "smc +0: the storing run");
        check(24'h8214, 32'h00000002, "smc +0: the run after");
        check(24'h8218, 32'h00000002, "smc +1: the storing run");
        check(24'h821C, 32'h00000002, "smc +1: the run after");
        check(24'h8220, 32'h00000002, "smc +2: the storing run");
        check(24'h8224, 32'h00000002, "smc +2: the run after");
        check(24'h8228, 32'h00000002, "smc pair: the storing run");
        check(24'h822C, 32'h00000002, "smc pair: the run after");
`ifndef SLIP_TEST
        if (dut.ph_slip) begin $display("FAIL: the 7M aligner slipped"); errors = errors + 1; end
`endif
        if (!dut.ph_locked) begin $display("FAIL: the 7M aligner is not locked"); errors = errors + 1; end
        $display("clock switches: %0d; SDRAM mode loads: %0d", n_switch, u_sdram.n_mrs);
        if (n_switch != 4) begin $display("FAIL: expected 4 clock switches (16x, 20x, 22x, 12x)"); errors = errors + 1; end
        // v2.0: 12x -> 16x loads CL3, 16x -> 20x keeps it, 20x -> 12x loads
        // CL2: still 3 (step 13: 16x -> 14x loaded CL2, 14x -> 12x none)
        if (u_sdram.n_mrs != 3) begin $display("FAIL: expected 3 SDRAM mode loads (init, CL3, CL2)"); errors = errors + 1; end
`endif
`ifdef FASTMEM
        // step 26c (test_top.s): longword writes at 2 mod 4
        check(24'h82C0, 32'h11223344, "2mod4 pair write");
        check(24'h82C4, 32'h00003344, "2mod4 second word");
        check(24'h82CC, 32'h55667788, "1 KB end long");
        check(24'h82D0, 32'h00007788, "1 KB end second word");
        check(24'h82C8, 32'h00000005, "2mod4 pair drops code");
        check(24'h82D4, 32'h11223344, "2mod4 pair from SDRAM");
        check(24'h82D8, 32'h00003344, "2mod4 2nd col SDRAM");
        // step 27 (test_top.s): predicted data reads
        check(24'h82DC, 32'h1C202428, "predicted pairs, sum");
        check(24'h82E0, 32'hCAFEF00D, "predicted long after a write to it");
        check(24'h82E4, 32'h00001234, "predicted word after a write to it");
        check(24'h82E8, 32'h000002CF, "predicted bytes, sum");
        check(24'h82EC, 32'h33334444, "predicted pair at 2 mod 4");
        check(24'h82F0, 32'h11112222, "pair at 2 mod 4 before it");
        check(24'h82F4, 32'hCAFEF00D, "predicted entry evicted");
        // step 31 (test_top.s): jumps into code stored just before
        check(24'h82F8, 32'h00000002, "early fetch: code rewritten (pair)");
        check(24'h82FC, 32'h00000007, "early fetch: code rewritten (word)");
        if (dut.cpu.dp_hits2 == 0 || dut.cpu.dp_hits1 == 0) begin $display("FAIL: no predicted data reads (single %0d, pairs %0d)", dut.cpu.dp_hits1, dut.cpu.dp_hits2); errors = errors + 1; end
        if (wp2 == 0) begin $display("FAIL: no pair write at 2 mod 4"); errors = errors + 1; end
        else $display("ok   pair writes at 2 mod 4: %0d", wp2);
`endif
`ifdef TG68_PERF
        // step 18 (test_top.s): the counters through the registers
        check(24'h8260, 32'h00001400, "perf: frozen at power-on, 20 counters");
        check(24'h8268, 32'h00000000, "perf: steps, bits 39:32");
        check(24'h8274, 32'h00005400, "perf: frozen by an Amiga reset");
        check(24'h8278, 32'h00009400, "perf: run clears the reset flag");
        check(24'h827C, 32'h00000000, "perf: cleared");
        check(24'h8280, 32'h00001401, "perf: frozen, counter 1, wrong key ignored");
        if (rd32(24'h8264) < 50 || rd32(24'h826C) == 0 || rd32(24'h826C) != rd32(24'h8270)) begin
            $display("FAIL perf: steps %0d (>= 50 expected), clocks %0d then %0d (frozen: equal, not 0)",
                     rd32(24'h8264), rd32(24'h826C), rd32(24'h8270));
            errors = errors + 1;
        end else
            $display("ok   perf: %0d kernel steps in the run, %0d clocks, unchanged while frozen", rd32(24'h8264), rd32(24'h826C));
`endif
        // step 17 (test_top.s, the 8F50 markers)
        check(24'h8230, 32'h0000FA57, "step 17: code kept over writes to its index");
        check(24'h8234, 32'h00001717, "step 17: a write to the code drops it");
        check(24'h8238, 32'h00000007, "step 17: pair write, second word's index kept");
        check(24'h823C, 32'h00000009, "step 17: pair write over the code");
        check(24'h8240, 32'h0000FA57, "step 17: chip code kept over a fast RAM write");
        check(24'h8244, 32'h00001719, "step 17: a write through the chip RAM mirror");
        check(24'h8248, 32'h00000002, "step 17: fill on the lookup edge, storing run");
        check(24'h824C, 32'h00000002, "step 17: fill on the lookup edge, the run after");
        check(24'h8250, 32'h00000002, "step 17: fill in the decision clock, storing run");
        check(24'h8254, 32'h00000002, "step 17: fill in the decision clock, the run after");
        $display("step 17 entry checks: %0d, failed %0d", ic17_n, ic17_bad);
        if (ic17_n != 14) begin $display("FAIL: expected 14 step 17 entry checks"); errors = errors + 1; end
        if (ic17_bad) errors = errors + ic17_bad;
        check(24'h8120, 32'h13579BDF, "fast RAM $08000000");
        check(24'h8124, 32'h2468ACE0, "fast RAM $08FFFFFC");
        check(24'h8128, 32'h0000FA57, "code run from fast RAM");
        check(24'h812C, 32'h0000BEEF, "patched code (cache)");
        check(24'h8150, 32'h11112222, "long via prefetch");
        check(24'h8154, 32'h00003333, "prefetch vs write");
        check(24'h8158, 32'h00006644, "prefetch vs byte write");
        check(24'h815C, 32'h00008E90, "sequential word reads");
        check(24'h8160, 32'hCAFEBABE, "MapROM shadow read");
        check(24'h8164, 32'h00000000, "MapROM off: real ROM");
        check(24'h8168, 32'h0BADF00D, "dcache: long hit");
        check(24'h816C, 32'h0000005A, "dcache: byte write");
        check(24'h8170, 32'h00005678, "dcache: word write");
        check(24'h8174, 32'h110F4444, "dcache: same index");
        check(24'h8178, 32'h00002222, "dcache: write while off");
        check(24'h817C, 32'h02040608, "dcache: ROM data");
        check(24'h8180, 32'h00002F40, "dcache: two-pass sum");
        check(24'h8184, 32'h00007777, "cache: word write");
        check(24'h8188, 32'h0000BBCC, "cache: byte write");
        check(24'h818C, 32'h00001515, "cache: write, caches off");
        check(24'h8190, 32'h00000000, "cache: MapROM flush");
        check(24'h8194, 32'h8AACCEF0, "pair: imm32 + abs.L");
        check(24'h8198, 32'h31323399, "pair: partner not cached");
        check(24'h819C, 32'h51525354, "pair write, from SDRAM");
        check(24'h81A0, 32'h61626364, "misaligned long write");
        check(24'h81A4, 32'h81828384, "pair write over cache");
        check(24'h81A8, 32'h91929394, "pair read, miss");
        check(24'h81AC, 32'h91929394, "pair read, then hit");
        check(24'h81B0, 32'h91929394, "pair read, caches off");
        $display("pair reads from the SDRAM: %0d; instruction-stream pairs: %0d from the cache, %0d from the SDRAM", rd_pairs, ipair_hit, ipair_rd);
        if (rd_pairs < 4) begin $display("FAIL: pair reads (32-bit SDRAM) barely used"); errors = errors + 1; end
        if (hit_4f00 < 1) begin $display("FAIL: a pair read did not fill both words of the data cache"); errors = errors + 1; end
        $display("pair writes: %0d; SDRAM model timing violations: %0d", wr_pairs, u_sdram.n_err);
        if (wr_pairs < 4) begin $display("FAIL: pair writes (32-bit SDRAM) barely used"); errors = errors + 1; end
        if (u_sdram.n_err) begin $display("FAIL: SDRAM model timing violations"); errors = errors + 1; end
        if (dut.g_sdram.u_sdram.pre_bad) begin $display("FAIL: %0d SDRAM requests used a stale open-row decision", dut.g_sdram.u_sdram.pre_bad); errors = errors + 1; end
        $display("data cache hits: %0d; hits checked against the CPU's writes %0d (stale: %0d); pair hits %0d; shortest direct request->ack %0d clocks",
                 dc_hits, hit_chk, hit_bad, long_hits, dp_min);
        if (long_hits < 4) begin $display("FAIL: pair hits (32-bit data path) barely used"); errors = errors + 1; end
        if (hit_bad) errors = errors + 1;
        if (hit_chk < 64) begin $display("FAIL: cache-hit oracle barely used"); errors = errors + 1; end
        // tg68_bus's speculative read relies on no answer before CCMP
        // (step 32: 2 with the early request; the adapter must not see the
        // answer in CCMP, the clock after a lookup's speculative request)
        if (dp_min < 2) begin $display("FAIL: SDRAM answered in %0d clocks", dp_min); errors = errors + 1; end
        if (e_bad) errors = errors + 1;
        if (dc_hits < 64) begin $display("FAIL: data cache barely used"); errors = errors + 1; end
        check(24'h8130, 32'h33333333, "IRQ3 via VPA autovec");
`else
        check(24'h8120, 32'h33333333, "IRQ3 via VPA autovec");
        $display("cache hits checked against the CPU's writes %0d (stale: %0d); pair hits %0d", hit_chk, hit_bad, long_hits);
        if (hit_bad) errors = errors + 1;
`endif
        check(24'h8140, 32'h00000055, "ROM code via cache");
        check(24'h8FF0, 32'h600DC0DE, "done marker");
        check_shifts;
        if (iacks != 1) begin $display("FAIL IACK count %0d", iacks); errors = errors + 1; end
        if (unmapped)   begin $display("FAIL %0d unmapped accesses reached the MB", unmapped); errors = errors + 1; end
`ifdef SLIP_TEST
        // step 37: no slip through the bursts, the longest run 15, then one
        // re-lock on the permanent shift (ph_slip set, locked again)
        if (slip_burst_n != 4 || slip_seen != 0 || slip_max_seen != 15) begin
            $display("FAIL: 7M bursts: %0d done, slip %0d, longest run %0d (want 4, 0, 15)", slip_burst_n, slip_seen, slip_max_seen); errors = errors + 1;
        end
        if (!dut.ph_slip || !dut.ph_locked) begin $display("FAIL: the permanent 7M shift was not re-locked (slip %0d, locked %0d)", dut.ph_slip, dut.ph_locked); errors = errors + 1; end
        else $display("ok   the permanent 7M shift: one re-lock, locked again");
        // step 37: the permanent 7M shift sets ph_slip, which lights red;
        // only a stall or a halt may not
        if (led_r && !dut.ph_slip) begin $display("FAIL red LED (stall)"); errors = errors + 1; end
`else
        if (led_r)      begin $display("FAIL red LED (stall)"); errors = errors + 1; end
`endif
        if (dut.cpu.fp_chk_bad) begin $display("FAIL: %0d predicted fetches differed from the cache's own lookup", dut.cpu.fp_chk_bad); errors = errors + 1; end
        $display("predicted fetches %0d (checked at the kernel's sample clock: %0d)", dut.cpu.fp_hits, fp_chk);
        if (dut.cpu.ef_chk_bad) begin $display("FAIL: %0d early fetches differed from the cache's own lookup", dut.cpu.ef_chk_bad); errors = errors + 1; end
        $display("early fetches %0d (checked at the kernel's sample clock: %0d)", dut.cpu.ef_hits, ef_chk);
        if (dut.cpu.dp_chk_bad) begin $display("FAIL: %0d predicted data reads differed from the cache's own lookup", dut.cpu.dp_chk_bad); errors = errors + 1; end
        $display("predicted data reads %0d single, %0d pairs (checked at the kernel's sample clock: %0d)", dut.cpu.dp_hits1, dut.cpu.dp_hits2, dp_chk);
        if (dut.cpu.cc_bad) begin $display("FAIL: %0d CCMP compares used registered inputs that differ from a_r", dut.cpu.cc_bad); errors = errors + 1; end
        if (dut.cpu.dp_eok_bad) begin $display("FAIL: %0d clocks dp_eok differed from its two terms (step 36)", dut.cpu.dp_eok_bad); errors = errors + 1; end
        if (dut.cpu.ef_ok_bad) begin $display("FAIL: %0d early-fetch hits differ from the unfolded terms (step 34)", dut.cpu.ef_ok_bad); errors = errors + 1; end
        if (dut.cpu.fp_ok_bad) begin $display("FAIL: %0d predicted-fetch hits differ from the unfolded terms (step 34)", dut.cpu.fp_ok_bad); errors = errors + 1; end
        $display("step 34: hits refused by the early cache-on sample: early fetch %0d, predicted fetch %0d", dut.cpu.ef_ok_late, dut.cpu.fp_ok_late);
        if (dut.cpu.iw_ra_bad) begin $display("FAIL: %0d DECIDE cache reads did not use the kernel's address", dut.cpu.iw_ra_bad); errors = errors + 1; end
        if (dut.cpu.iw_skip_bad) begin $display("FAIL: %0d skipped instruction-cache drops left the written address cached", dut.cpu.iw_skip_bad); errors = errors + 1; end
        $display("instruction-cache drops skipped (entry held another address) %0d; forced by a cache write in between %0d", dut.cpu.iw_skips, dut.cpu.iw_forced);
        if (errors) $display("FAILED, %0d errors", errors); else $display("PASS");
        $finish;
`endif
    end
`ifndef TG68_X16
    // step 35: the quarter samplers change only on their own clkq edge
    // (the asynchronous class X in check_timing), and at 12x (clkq = clk)
    // repeat the rising / falling samples; every calibration's four points
    realtime t_qp = 0, t_qn = 0;
    integer  q_bad = 0, n_qcal = 0;
    always @(posedge dut.clkq) t_qp = $realtime;
    always @(negedge dut.clkq) t_qn = $realtime;
    always @(dut.q7_smp)  if ($realtime != t_qp && $realtime > 1000) begin q_bad = q_bad + 1; if (q_bad <= 3) $display("FAIL: q7_smp changed off a clkq rising edge"); end
    always @(dut.q7n_smp) if ($realtime != t_qn && $realtime > 1000) begin q_bad = q_bad + 1; if (q_bad <= 3) $display("FAIL: q7n_smp changed off a clkq falling edge"); end
    // clkq's offset from clk: a quarter period at 16x / 20x / 22x, none at
    // 12x (checked on every clkq rising edge while the clock is settled)
    realtime t_cp = 0;
    integer  q_off_n = 0;
    always @(posedge dut.clk) t_cp = $realtime;
    always @(posedge dut.clkq) if ($realtime > 50000 && dut.sp == 0 && dut.clk_cur == dut.spd) begin : qoff
        real per, want, got;
        per  = (dut.spd == 2'd0) ? 11.7464 : (dut.spd == 2'd1) ? 7.0478 : (dut.spd == 2'd2) ? 8.8098 : 6.4071;
        want = (dut.spd == 2'd0 || dut.u_clkgen.QUARTER == 0) ? 0.0 : per / 4.0;
        got  = $realtime - t_cp;
        if (got > per - 0.01) got = got - per;
        q_off_n = q_off_n + 1;
        if (got < want - 0.05 || got > want + 0.05) begin
            q_bad = q_bad + 1;
            if (q_bad <= 3) $display("FAIL: clkq %.3f ns after clk at speed %0d, want %.3f", got, dut.spd, want);
        end
    end
    reg qcal_d = 1'b0;
    always @(posedge dut.clk) begin
        qcal_d <= dut.cal_on;
        if (qcal_d && !dut.cal_on) begin
            n_qcal = n_qcal + 1;
            $display("7M points after calibration %0d at speed %0d: moved fall %b rise %b q %b qn %b; edge vs fall: rise %0d q %0d qn %0d (clocks); in use %s",
                     n_qcal, dut.spd, dut.cal_jf, dut.cal_jr, dut.cal_jq, dut.cal_jqn,
                     dut.dr7, dut.dq7, dut.dqn7, dut.smp_r ? "rise" : "fall");
            if ((dut.spd == 2'd0 || dut.u_clkgen.QUARTER == 0) && (dut.fr_q != dut.fr_r || dut.fr_qn != dut.fr_f)) begin
                q_bad = q_bad + 1;
                $display("FAIL: at 12x the quarter samples differ from rise / fall (clkq should be clk)");
            end
        end
    end
`endif
    initial begin #40ms; $display("TIMEOUT"); $finish; end
endmodule

// Behavioural stand-in for the ECP5 output DDR primitive.
module ODDRX1F (input D0, D1, SCLK, RST, output Q);
    assign Q = SCLK ? D0 : D1;
endmodule
