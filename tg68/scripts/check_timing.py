#!/usr/bin/env python3
"""Multicycle-aware timing check for the Base64 TG68 build.

nextpnr only knows single-cycle timing, so it reports the TG68 kernel as
failing 85 MHz. The kernel is a multicycle design (every register is gated by
clkena, and tg68_bus.v guarantees the spacing), so that report is not the
whole truth. This script re-times the routed design from nextpnr's SDF
(--sdf) and applies the budgets the adapter actually provides:

  start               end              budget (master clocks)
  ordinary logic      anything         1
  cpu.k_clkena        anything         1      (it IS the single-cycle part)
  adapter -> kernel   kernel register  min(DIN+1, STEP-1)
                                              (data_in/IPL/berr/nReset)
  kernel register     kernel register  STEP
  kernel register     adapter          SETTLE
  bus outputs and     anything         ASU+1  (address/FC/RW/write data change
  registered address                           only at DECIDE, with AS high, and
  decodes                                      AS falls ADDR_SETUP clocks later)
  config registers    anything         4      (autoconfig base/configured and
                                               maprom bits: written by a CPU
                                               cycle to another slave, static
                                               for thousands of clocks after;
                                               SDRAM init_done: set once)
  anything            k_din (data in)  DATA   (latched DATA_DELAY clocks after
                                               DTACK; every slave holds its read
                                               data from DTACK until AS rises)

SDRAM data pins (step 24): the pad -> register paths of sdram_dq, which
start at no register, get two rows of their own after the table (below).

Usage: check_timing.py design.sdf [--freq 86] [--step 4 --settle 3 --din 1 --asu 1]
                       [--pin-setup 4.50 --pin-hold 1.55 | --no-pins]
Exit status 0 if every path meets its budget.
"""
import argparse, collections, re, sys

ap = argparse.ArgumentParser()
ap.add_argument('sdf')
ap.add_argument('--freq', type=float, default=86.0)
ap.add_argument('--step', type=int, default=4)
ap.add_argument('--settle', type=int, default=3)
ap.add_argument('--din', type=int, default=1)
ap.add_argument('--data', type=int, default=2, help='tg68_bus DATA_DELAY')
ap.add_argument('--asu', type=int, default=1, help='tg68_bus ADDR_SETUP')
ap.add_argument('--paths', type=int, default=3, help='paths to print per class')
# step 24: the SDRAM data pin -> register limits (see the pin rows below)
ap.add_argument('--pin-setup', type=float, default=4.50, help='SDRAM data pin path, longest (ns)')
ap.add_argument('--pin-hold', type=float, default=1.55, help='SDRAM data pin path to cpu.*, shortest (ns)')
ap.add_argument('--no-pins', action='store_true', help='leave the SDRAM pin rows out')
args = ap.parse_args()
T = 1e6 / args.freq                      # ps

txt = open(args.sdf).read()

def unesc(s):
    return re.sub(r'\\(.)', r'\1', s)

def dmax(tok):
    # "(a:b:c)" -> c ; "()" -> 0
    m = re.findall(r'\(([-\d.]*):([-\d.]*):([-\d.]*)\)', tok)
    return max([float(x[2]) for x in m if x[2]] or [0.0])

# ---- parse ---------------------------------------------------------------
edges = collections.defaultdict(list)    # node -> [(succ, delay)]
clk2q = {}                               # FF output node -> (inst, delay)
setup = {}                               # endpoint node -> (inst, setup)
clkpin_delay = {}                        # inst -> clock arrival at its CLK

cell_re = re.compile(r'\(CELL\s*\(CELLTYPE\s+"([^"]*)"\)\s*\(INSTANCE\s*([^)]*)\)(.*?)\n  \)\n', re.S)
tok = r'((?:\\.|[^\s()\\])+)'
ic_re = re.compile(r'\(INTERCONNECT\s+' + tok + r'\s+' + tok + r'\s+(\([^)]*\))')
io_re = re.compile(r'\(IOPATH\s+(\((?:posedge|negedge)\s+' + tok + r'\)|' + tok + r')\s+' + tok + r'\s+(\([^)]*\))')
su_re = re.compile(r'\((SETUP|RECOVERY|SETUPHOLD)\s+(?:\((?:posedge|negedge)\s+' + tok + r'\)|' + tok + r')\s+\((?:posedge|negedge)\s+' + tok + r'\)\s+(\([^)]*\))')
CLOCK_PINS = {'CLK', 'CLKA', 'CLKB', 'CLK0', 'CLK1', 'CLK2', 'CLK3', 'SCLK', 'ECLK', 'WCK', 'RCLK', 'WCLK'}

def cells(txt):
    # nextpnr's closing-paren indentation is not consistent, so split on the
    # CELL headers rather than matching blocks.
    for chunk in re.split(r'\n\s*\(CELL\b', txt)[1:]:
        m = re.match(r'\s*\(CELLTYPE\s+"([^"]*)"\)\s*\(INSTANCE\s*((?:\\.|[^)\\])*)\)', chunk)
        if m: yield m.group(1), m.group(2), chunk[m.end():]

for ctype, inst, body in cells(txt):
    inst = unesc(inst.strip())
    if inst == '':
        for a, b, d in ic_re.findall(body):
            a, b = unesc(a), unesc(b)
            edges[a].append((b, dmax(d)))
            if b.endswith('/CLK'):
                clkpin_delay[b[:-4]] = dmax(d)
        continue
    for m in io_re.finditer(body):
        full, clkp, inp, outp, d = m.groups()
        outp = unesc(outp)
        if not clkp and unesc(inp) in CLOCK_PINS:
            clkp = unesc(inp)
        if clkp:                          # clock-to-output arc
            node = inst + '/' + outp
            clk2q[node] = (inst, max(clk2q.get(node, (inst, 0))[1], dmax(d)))
        else:
            edges[inst + '/' + unesc(inp)].append((inst + '/' + outp, dmax(d)))
    for kind, pin1, pin2, clkp, d in su_re.findall(body):
        node = inst + '/' + unesc(pin1 or pin2)
        setup[node] = (inst, max(setup.get(node, (inst, 0))[1], dmax(d)))

# ---- classify --------------------------------------------------------------
# k_clkena_lw (kernel change 2) is a second clkena register, set on the same
# edge: a single-cycle start into the kernel. yosys may name it after the
# kernel port it drives (cpu.core.clkena_lw_in) or the kernel net
# (clkena_lw); without 'clkena_lw' here that name would class it as a
# kernel register and give its paths a fake 4T budget.
CLKENA = re.compile(r'(^|\.)(k_clkena|clkena_in|clkena_lw)(\[|_|$)')
# k_long_ack (step 7, the 32-bit data path) is set at DECIDE and only ever
# changes >= 2 clocks before the kernel samples it, like data_in; tb_top.sv
# and tb_tg68_bus.sv assert that on every kernel step.
KIN = re.compile(r'(^|\.)(k_din|data_in|k_ipl|ipl|IPL|k_berr|berr|k_nreset|nReset|nreset|k_long_ack)(\[|_|$)')
# ...and the slaves' registered address decodes, which follow the address one
# clock later and are only acted on once AS is low (AS falls 3 clocks after
# the address changes, so they have 3T; 2T is used).
BUSOUT = re.compile(r'^(cpu\.(a_r|fc_r|eRWn|oEdb|eab|FC\d)|core_a|core_fc|core_rw|core_dout|hi_null_r'
                    r'|cpu\.dp_(we|wdata|be)|cpu\.pf_a'
                    # step 15: the fetch predictor's compare copy of its address.
                    # fp_v, which gates its only user (fp_hit), is cleared on the
                    # edge fp_ac loads and set >= 3 clocks later (tb-asserted)
                    r'|cpu\.fp_ac'
                    # a_r bits that yosys named after the slave port they drive
                    r'|g_\w+\.u_\w+\.(a|a_high|a_low|region)'
                    r'|g_fastmem\.u_fastmem\.(owns_r|cpu_win_r|mr_win_r|saddr_r|saddr)'
                    r'|g_fastmem\.u_turbomem\.rom_win_r|g_sd\.u_sd\.sd_hit_r)(_|\[|$)')
STATIC = re.compile(r'^(g_(fastmem|sd)\.u_\w+\.(maprom_active|maprom_load|configured|addr_match|'
                    r'tm_configured|sd_configured|base|base_sd|tm_base|base_addr\w*|cpu_base\w*)'
                    # the same MapROM bits, named after the adapter's ports
                    r'|cpu\.mr_(active|load)'
                    # fastmem_zii's configured/addr_match (above), when yosys
                    # names the flip-flops after the top-level wires they
                    # drive (fm_cfg_on = configured, fm_cfg_match = addr_match;
                    # seen in the step 6 build)
                    r'|(g_fastmem\.u_fastmem\.)?fm_cfg_(on|match)'
                    # (...and inside the fast RAM instance: seen in the step
                    # 13 build, g_fastmem.u_fastmem.fm_cfg_match = addr_match)
                    r'|g_sdram\.u_sdram\.init_done'
                    # step 26b: the kernel-option bit (turbomem_zii, key $5E
                    # at +$F00E), written by a CPU cycle to the board's own
                    # registers: the kernel decodes no instruction for >= 4
                    # clocks after that write (its next decode step is the
                    # adapter's STEP away), and nothing reads it but the
                    # kernel's decode; names as for the MapROM bits
                    r'|(g_fastmem\.u_turbomem\.)?kopt_br'
                    # step 13, the run-time speed settings: spd and what is
                    # registered from it (7M grid count and half point, 1 ms
                    # count, rt_ hold, SD clock stretch), clk_sel, and the
                    # SDRAM read timer's CAS latency. They change only in the
                    # switch sequencer's SW state (cas_lat_r in the
                    # controller's config state), with the CPU held and the
                    # buses and SDRAM idle; the sequencer then waits 64
                    # clocks and 8 7M edges (SDRAM: >= 4 clocks before the
                    # next request) before anything uses them. yosys merges
                    # spd, ph_top and ph_half into spd_hold2/spd_lox.
                    # NOT cl3_now: the sequencer reacts to it the next clock.
                    # (v2.0: spd_rfc, the SDRAM's tRFC + 2 at 20x, likewise;
                    # exp-22x: spd_xl, tRP + 1 and tRFC + 1 more at 22x)
                    r'|spd|ph_top|ph_half|ms_top|spd_hold2|spd_lox|spd_rfc|spd_xl|clk_sel'
                    r'|g_sdram\.u_sdram\.cas_lat_r|g_sd\.u_sd\.\w*lo_x\w*)(_|\[|$)')
# Instruction cache RAM and its registers: ordinary single-cycle logic, but
# listed separately because a cache hit loads k_din one clock after ic_qd,
# so it must NOT get the 2T read-data-latch budget the slaves get.
ICACHE = re.compile(r'^cpu\.(ic_|dc_|g_dcache\.|dp_q|pf_d)')
# step 35: the two extra 7 MHz samplers are clocked by clkq, the system
# clock a quarter period later (clkgen.v), and feed only 2-flop
# synchronisers on clk (tb_top asserts that they change only on clkq's
# edges and that only q7_s / q7n_s read them): an asynchronous crossing,
# like the 7M pin itself, so their paths are not timed (class X, dropped).
ASYNC7 = re.compile(r'^(q7_smp|q7n_smp)(_|\[|$)')
def start_class(inst):
    if ASYNC7.match(inst): return 'X'
    if ICACHE.match(inst): return 'I'
    if STATIC.match(inst): return 'S'
    if BUSOUT.match(inst): return 'A'
    if inst.startswith('cpu.') and CLKENA.search(inst): return 'C'
    # (not the kernel's own registers, cpu.core.cpu.*: yosys names some of
    # them after nets such as nReset, and they are kernel starts whatever
    # their name says; adapter registers named after a kernel PORT sit at
    # cpu.core.<port>, one level up. Seen in the step 7 build.)
    if inst.startswith('cpu.') and not inst.startswith('cpu.core.cpu.') \
            and (KIN.search(inst) or KDIN.match(inst)): return 'M'
    if inst.startswith('cpu.core.'):                    return 'K'
    # The adapter's own control registers (sequencer state, timers, flags).
    # Ordinary 1T logic like 'O', but split out because 'O' -> read-data
    # latch has the slaves' 2T data budget, and these registers also steer
    # k_din/ic_wd/dc_wd on single-cycle transitions (CCMP, DDATA, DECIDE).
    # (not the strobe ports: AS/UDS/LDS reach the slaves and the read-data
    # mux like any slave-side logic, and read data is latched 2 clocks
    # after DTACK)
    if inst.startswith('cpu.') and not re.match(r'^cpu\.(ASn|UDSn|LDSn)(_|\[|$)', inst):
        return 'Q'
    return 'O'
# The adapter's read-data register. yosys may name it after the kernel port
# it drives (cpu.core.data_in), but it lives in tg68_bus, not the kernel.
# ic_wd (the cache fill data) is latched from iEdb on the same edge as k_din,
# under the same guarantee, so it is the same kind of endpoint.
KDIN = re.compile(r'^cpu\.(k_din|core\.data_in|ic_wd|dc_wd)(_|\[|$)')
# fastmem_zii's registered window decode. It is read by the CPU adapter (the
# instruction cache, the direct SDRAM path) one clock after the address
# changes, so the path INTO it is single-cycle whatever the address's own
# budget is.
# (saddr_r is NOT here: it is built from the kernel's address, final at
# DECIDE, and held while a request is outstanding, so the controller sees
# it two clocks after it last changed -- a bus-output start, above.)
WINREG = re.compile(r'^g_fastmem\.u_fastmem\.(owns_r|cpu_win_r|mr_win_r|fm_win)(_|\[|$)')
# The cache RAMs (block RAM). Their read address is the kernel's own address,
# and the read that counts is the one on the edge INTO DECIDE (tg68_bus EARLY
# LOOKUP, step 6): SETTLE-1 clocks after the kernel's registers moved, not
# SETTLE. Every kernel-started path into these cells gets that shorter budget
# (address, and conservatively every other pin); paths from anything else are
# ordinary 1T logic, as before.
CRAM = re.compile(r'^cpu\.(ic_data|ic_tag|g_dcache\.dc_data|g_dcache\.dc_tag'
                  # step 27: the data-read predictor's go registers are
                  # loaded from the kernel's outputs (bus state, pair offer,
                  # address) on the same edge, two clocks after the kernel's
                  # registers moved (fp_s2; tb_top asserts that k_long_ack_p
                  # and dp_sgo rise and dp_am changes on no other edge), so
                  # their kernel-started paths get the same SETTLE-1.
                  # k_long_ack_p as a start is adapter -> kernel ('M', KIN).
                  # step 30: k_long_ack_w, a posted pair write's ack, loaded on
                  # that edge in the same way (the same tb assertion)
                  # step 34: ef_am (step 31's early-fetch address match) is
                  # loaded on that same fp_s2 edge from the kernel's address,
                  # so it is the same 2-clock case; it had been left out (the
                  # path then had 5-6 ns of slack at 2T, so no build passed on
                  # the 3T budget it got). ef_ok, step 34's fold of ef_hit0's
                  # register terms, loads on that edge too (tb_top asserts
                  # ef_am and ef_ok change on no other edge).
                  r'|k_long_ack_p|k_long_ack_w|dp_am|dp_sgo|ef_am|ef_ok)(\.|_|\[|$)')
# k_din_dw / k_din_dsel (step 11) are loaded at the SDRAM controller's ack
# from its read data, in the clock the data arrives: single-cycle endpoints,
# not read-data latches (whose 2T budget is for slaves that hold their data
# from DTACK on). As starts they stay adapter -> kernel (KDIN, 'M').
KDW = re.compile(r'^cpu\.(k_din_dw|k_din_dsel)(_|\[|$)')
# step 32: an early SDRAM request (tg68_bus REQ0) uses the controller's
# open-row decision registered from saddr_r one clock after saddr_r loads
# the final address, and saddr_r loads it 2 clocks after the kernel moved.
# So kernel -> saddr_r gets SETTLE-1 (class R), and saddr_r -> pre_open /
# pre_hit / pre_ras 1T ('P'). saddr_r -> the command registers keeps its
# 2T (the early request is only made when saddr_r does not change on its
# edge; tb_top asserts both).
SADDR_END = re.compile(r'^g_fastmem\.u_fastmem\.saddr_r(_|\[|$)')
PRE_END = re.compile(r'^g_sdram\.u_sdram\.pre_(open|hit|ras)(_|\[|$)')
def end_class(inst):
    if SADDR_END.match(inst): return 'R'
    if PRE_END.match(inst): return 'P'
    if KDW.match(inst): return 'O'
    if KDIN.match(inst): return 'D'
    if CRAM.match(inst): return 'R'
    if WINREG.match(inst): return 'W'
    return 'K' if inst.startswith('cpu.core.') else 'O'

# Adapter -> kernel: data_in and berr change at the data latch, and the
# kernel samples them on the clock after clkena is set: DIN+1. IPL changes
# on a clkena edge (STEP); nReset one clock after one (STEP-1).
M_BUDGET = min(args.din + 1, args.step - 1)
BUDGET = {('O','O'): 1, ('O','K'): 1, ('C','O'): 1, ('C','K'): 1,
          ('M','K'): M_BUDGET, ('M','O'): 1,
          ('K','K'): args.step, ('K','O'): args.settle,
          ('O','D'): args.data, ('C','D'): 1, ('M','D'): 1, ('K','D'): args.settle,
          # the AS pin falls ADDR_SETUP+1 clocks after the address changes
          # (strobe pipeline), and the slaves act on it from then on.
          ('A','O'): args.asu + 1, ('A','K'): args.asu + 1, ('A','D'): args.asu + 1,
          ('S','O'): 4, ('S','K'): 4, ('S','D'): 4,
          ('I','O'): 1, ('I','K'): 1, ('I','D'): 1,
          ('O','W'): 1, ('A','W'): 1, ('C','W'): 1, ('M','W'): 1, ('K','W'): 1,
          ('S','W'): 1, ('I','W'): 1,
          ('Q','O'): 1, ('Q','K'): 1, ('Q','D'): 1, ('Q','W'): 1}
for _c in 'OCMKASIQ':                     # cache RAM endpoints: as 'logic' ...
    BUDGET[(_c, 'R')] = BUDGET[(_c, 'O')]
BUDGET[('K', 'R')] = args.settle - 1      # ... except the early read
for _c in 'OCMKASIQ':                     # step 32: saddr_r -> pre_*: 1T
    BUDGET[(_c, 'P')] = BUDGET[(_c, 'O')]
BUDGET[('A', 'P')] = 1

# ---- longest paths, one arrival per start class ------------------------------
indeg = collections.Counter()
nodes = set(edges) | set(clk2q)
for a, succ in edges.items():
    for b, _ in succ:
        indeg[b] += 1; nodes.add(b)
arr = {}                                  # node -> {cls: (time, pred, startinst)}
for node, (inst, d) in clk2q.items():
    c = start_class(inst)
    if c == 'X': continue                 # step 35: asynchronous starts
    arr.setdefault(node, {})[c] = (clkpin_delay.get(inst, 0.0) + d, None, inst)
order = collections.deque(n for n in nodes if indeg[n] == 0)
seen = 0
while order:
    n = order.popleft(); seen += 1
    an = arr.get(n)
    for b, d in edges.get(n, ()):
        if an:
            ab = arr.setdefault(b, {})
            for c, (t, _, s) in an.items():
                if c not in ab or t + d > ab[c][0]:
                    ab[c] = (t + d, n, s)
        indeg[b] -= 1
        if indeg[b] == 0: order.append(b)
if seen < len(nodes):
    print('warning: %d nodes in combinational loops were not timed' % (len(nodes) - seen))

# ---- check -----------------------------------------------------------------
worst = collections.defaultdict(list)
for node, (inst, su) in setup.items():
    ec = end_class(inst)
    cap = clkpin_delay.get(inst, 0.0)
    for c, (t, pred, s) in arr.get(node, {}).items():
        budget = BUDGET[(c, ec)] * T
        slack = budget + cap - su - t
        worst[(c, ec)].append((slack, t, node, s))

def trace(node, c):
    out = []
    while node is not None:
        out.append(node)
        node = arr[node][c][1] if node in arr and c in arr[node] else None
    return out[::-1]

names = {'O': 'logic', 'C': 'clkena', 'M': 'adapter->kernel', 'K': 'kernel',
         'D': 'read-data latch', 'A': 'bus outputs', 'S': 'config regs',
         'I': 'icache/direct', 'W': 'window decode', 'Q': 'adapter ctrl',
         'R': 'cache RAM', 'P': 'SDRAM open-row decision'}
fail = False
print('Multicycle timing check at %.2f MHz (T = %.2f ns), STEP=%d SETTLE=%d DIN=%d DATA=%d'
      % (args.freq, T / 1000, args.step, args.settle, args.din, args.data))
print('%-34s %7s %9s %9s %6s' % ('path class', 'budget', 'worst ns', 'slack ns', 'paths'))
for key in sorted(worst, key=lambda k: min(x[0] for x in worst[k])):
    lst = sorted(worst[key])
    s0 = lst[0]
    bad = sum(1 for x in lst if x[0] < 0)
    fail |= bad > 0
    print('%-34s %5dT %9.2f %9.2f %6d%s' % (names[key[0]] + ' -> ' + names[key[1]],
          BUDGET[key], s0[1] / 1000, s0[0] / 1000, len(lst),
          ('   <-- %d FAIL' % bad) if bad else ''))

# ---- early fetch address (step 31) ---------------------------------------------
# The kernel's memaddr_delta_rega (kernel change 8, addr_early) moves on the
# kernel's step (T1) and the instruction cache reads it at T2 (ef_rsel), and
# ef_a / ef_t / ef_kill load from it at T2: ONE clock. The same register also
# reaches the cache RAMs through the kernel's address adders (addr_out ->
# k_addr), a 2-clock path ('K' -> 'R'), and the class table cannot tell the
# two apart at the RAM pins. So this row times the paths from those registers
# that use no carry-chain cell (CCU2: the adders) into the cache RAMs and the
# ef_ registers, at 1T. tb_top asserts ef_rsel == fp_s1 and that ef_a only
# loads on the fp_s1 edge.
EARLY = re.compile(r'^cpu\.core\.(cpu\.)?(memaddr_delta_rega|addr_early)(_|\[|$)')
EF_END = re.compile(r'^cpu\.(ic_data|ic_tag|ef_a|ef_t|ef_kill)(\.|_|\[|$)')
ef_arr = {}
for node, (inst, d) in clk2q.items():
    if EARLY.match(inst):
        ef_arr[node] = clkpin_delay.get(inst, 0.0) + d
ef_front = list(ef_arr)
for _ in range(64):
    nxt = []
    for n in ef_front:
        for b, d in edges.get(n, ()):
            if 'CCU2' in b:
                continue
            if ef_arr[n] + d > ef_arr.get(b, -1.0):
                ef_arr[b] = ef_arr[n] + d; nxt.append(b)
    ef_front = nxt
    if not ef_front:
        break
ef_worst = None
for node, (inst, su) in setup.items():
    if node in ef_arr and EF_END.match(inst):
        sl = T + clkpin_delay.get(inst, 0.0) - su - ef_arr[node]
        if ef_worst is None or sl < ef_worst[0]:
            ef_worst = (sl, ef_arr[node], node)
if not any(EARLY.match(i) for i, _ in clk2q.values()):
    print('early fetch address: no memaddr_delta_rega registers found  <-- FAIL')
    fail = True
elif ef_worst is not None:
    bad = ef_worst[0] < 0
    fail |= bad
    print('%-34s %5dT %9.2f %9.2f %6d%s' % ('early fetch addr -> icache (1T)', 1, ef_worst[1] / 1000,
          ef_worst[0] / 1000, 1, '   <-- 1 FAIL' if bad else ''))

# ---- SDRAM data pins (step 24) ------------------------------------------------
# The read data goes from the sdram_dq pads straight into fabric registers
# (sdram_ctrl rdata_live -> fastmem_zii's dp_rdata multiplexer -> cpu.k_din_dw,
# cpu.dp_q, cpu.pf_d), so every seed routes these paths differently, and no
# register starts them. The data's window at the pads, against the read edge
# E: it opens 1.5T - X before E and closes 0.5T - Y before E (the SDRAM's
# clock rises at our falling edge, u_sdram_clk; X = clock out + tAC + board,
# Y = clock out + tOH + board, fixed in ns). A path of D samples the pad at
# E - D: setup D <= 1.5T - X binds at 22x, hold D >= 0.5T - Y at 12x. A
# four-speed bitstream runs at both, so the limits do not follow --freq.
# They come from Glen's A500+ (step 23, scripts/sdram_pins.py):
#   build               22x                           longest  shortest (cpu.*)
#   exp_22x_7m seed 12  ran for a long time             4.47     1.60
#   exp_22x seed 15     ran the benchmarks              4.79     2.16
#   step23 seed 4       froze halfway through Frontier  4.79     2.47
#   step23 seed 7       froze on the switch             5.01     3.04
# setup 4.50 (4.79 counted as marginal), hold 1.55 (seed 12's 1.5996, the shortest that runs at
# 12x; no hold failure has been seen, so it is a bound from evidence). Change
# them only from hardware results.
if not args.no_pins:
    sys.path.insert(0, __import__('os').path.dirname(__import__('os').path.abspath(__file__)))
    from sdram_pins import pin_paths
    pp = pin_paths(edges, setup, clkpin_delay)
    if len(pp) == 0:
        print('sdram data pins: none in this design (no SDRAM)')
    elif len(pp) != 16:
        print('sdram data pins: %d of 16 found in the SDF  <-- FAIL' % len(pp))
        fail = True
    else:
        wl = max(pp, key=lambda k: pp[k][0]); ws = min(pp, key=lambda k: pp[k][2])
        for what, lim, val, pin, reg in (
                ('setup', args.pin_setup, pp[wl][0] / 1000, wl, pp[wl][1]),
                ('hold',  args.pin_hold,  pp[ws][2] / 1000, ws, pp[ws][3])):
            sl = (lim - val) if what == 'setup' else (val - lim)
            bad = sum(1 for k in pp if (pp[k][0] / 1000 > lim if what == 'setup' else pp[k][2] / 1000 < lim))
            fail |= bad > 0
            print('sdram data pins, %-5s  limit %5.2f  worst %5.2f  slack %+5.2f  (pin %d -> %s)%s'
                  % (what, lim, val, sl, pin, reg, ('   <-- %d pins FAIL' % bad) if bad else ''))

print()
for key in sorted(worst, key=lambda k: min(x[0] for x in worst[k])):
    for slack, t, node, s in sorted(worst[key])[:args.paths]:
        if slack > 2 * T and key[0] == 'O': continue
        print('[%s -> %s] slack %.2f ns, delay %.2f ns' % (names[key[0]], names[key[1]], slack / 1000, t / 1000))
        p = trace(node, key[0])
        insts = []
        for n in p:
            i = n.rsplit('/', 1)[0]
            if not insts or insts[-1] != i: insts.append(i)
        show = insts if len(insts) <= 8 else insts[:3] + ['... (%d more)' % (len(insts) - 6)] + insts[-3:]
        for i in show: print('      ' + i)
print('RESULT:', 'FAIL' if fail else 'PASS')
sys.exit(1 if fail else 0)
