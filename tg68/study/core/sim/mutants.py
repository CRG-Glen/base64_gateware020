#!/usr/bin/env python3
"""Stage A1: break each new mechanism on purpose and see the tests catch it.

  python3 study/core/sim/mutants.py [text]   (from tg68/, toolchain on PATH;
                                              text: only the mutants whose name has it)

Each mutant is one text replacement in the RTL or the microcode. With it
in place the supervisor test (run.sh sup 1 30) and the ISA test (run.sh
isa 1 6) are run and their differences counted; then the file is put back.
"broke" means the run did not reach its end (the program hung or left its
memory), which is a catch too. A mutant that neither test sees is reported
as MISSED. The last run is without a mutant, so the build folder is left
clean.
"""
import os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
CORE = os.path.join(HERE, '..')
TG = os.path.join(CORE, '..', '..')

MUTANTS = [
    ('frame builder: the format word without the format', 'rtl/cc_alu.v',
     "4'd8: b = {18'b0, vfmt, 3'b0, vec, 2'b0};", "4'd8: b = {18'b0, 1'b0, 3'b0, vec, 2'b0};"),
    ('frame builder: SR pushed after S and T changed', 'ucode/ucode.u',
     "au=SP+-SZ >ar wau=SP.l  b=T2 fn=B   wr.W", "au=SP+-SZ >ar wau=SP.l  a=SR fn=A   wr.W"),
    ('frame builder: the format $2 frame without its address', 'ucode/ucode.u',
     "EXC_S:  jcc:FMT0:EXC_0", "EXC_S:  jcc:T:EXC_0"),
    ('frame builder: VBR not added', 'ucode/ucode.u',
     "a=VBR b=VECO fn=ADD w=T0.l", "a=ZERO b=VECO fn=ADD w=T0.l"),
    ('two stacks: no change of stack pointer on an exception', 'ucode/ucode.u',
     "EXC:    a=SR fn=A w=T2.w  jcc:S:EXC_S", "EXC:    a=SR fn=A w=T2.w  jcc:T:EXC_S"),
    ('two stacks: no change of stack pointer when S is cleared', 'ucode/ucode.u',
     "SRFIN:  jcc:SKEEP:SRF_S", "SRFIN:  jcc:T:SRF_S"),
    ('privilege: the check in the micro-op (RTE, MOVE USP, MOVEC, ... to SR)', 'rtl/cc_core.v',
     "wire privv = go & ~sup &", "wire privv = go & ~sup & 1'b0 &"),
    ('privilege: the check at dispatch (MOVE to SR, MOVE from SR)', 'rtl/cc_seq.v',
     "wire bad_p  = dq[`D_PRIV] & ~sup;", "wire bad_p  = 1'b0;"),
    ('privilege: a privileged micro-op still writes its register', 'rtl/cc_core.v',
     "& ~((misc == `M_DBW) & cond_i) & ~privv;", "& ~((misc == `M_DBW) & cond_i);"),
    ('RTE: the format $2 check', 'rtl/cc_flags.v',
     "5'd18: cond_u = din[15:12] == 4'h2;", "5'd18: cond_u = 1'b0;"),
    ('RTE: every format taken as $2', 'rtl/cc_flags.v',
     "5'd18: cond_u = din[15:12] == 4'h2;", "5'd18: cond_u = 1'b1;"),
    ('trace: not put back after a redirect (a taken branch is not traced)', 'rtl/cc_seq.v',
     "else if (redirect) tpa <= tr_run;", "else if (redirect) tpa <= 1'b0;"),
    ('trace: illegal and privilege are traced too', 'ucode/ucode.u',
     "ILL:    au=IPC+-SZ ksz=W wau=T1.l  misc=VECK k=4  jump:EXC\n        misc=NOTRC",
     "ILL:    au=IPC+-SZ ksz=W wau=T1.l  misc=VECK k=4  jump:EXC\n        nop"),
    ('trace: the frame has the next PC as its address', 'rtl/cc_seq.v',
     "ipc_p <= exc ? opc1 : pc + 31'd1;", "ipc_p <= pc + 31'd1;"),
    ('SR: T0 and M not kept', 'rtl/cc_flags.v',
     "assign sr = {t, t0, s, m, 1'b0, im, 3'b000, ccr_now};", "assign sr = {t, 1'b0, s, 1'b0, 1'b0, im, 3'b000, ccr_now};"),
    ('SR: ORI to SR in supervisor mode writes CCR only', 'rtl/cc_core.v',
     "(isz == 2'd0) ? `M_CCR : sup ? `M_SR : `M_NONE;", "(isz == 2'd0) ? `M_CCR : sup ? `M_CCR : `M_NONE;"),
    ('MOVEC: any control register number accepted', 'rtl/cc_core.v',
     "((misc == `M_MCCHK) & ~mc_ok)", "((misc == `M_MCCHK) & 1'b0)"),
    ('MOVEC: CACR read back whole', 'rtl/cc_flags.v',
     "(mcn == 12'h002) ? {2'b00, cacr[1:0]} : 4'b0;", "(mcn == 12'h002) ? cacr : 4'b0;"),
    ('CHK: only the upper bound', 'rtl/cc_flags.v',
     "5'd22: cond_u = ccr[3] | cc_eval(4'b1110, ccr_now);", "5'd22: cond_u = cc_eval(4'b1110, ccr_now);"),
    ('TRAPV: V not looked at', 'ucode/ucode.u', "TRAPV2: jcc:V:EXC", "TRAPV2: jcc:T:EXC"),
    ('zero divide: the flags left alone', 'ucode/ucode.u',
     "DIV_Z:  a=ZERO fn=A cc=LOGIC fsz=W jump:EXC", "DIV_Z:  a=ZERO fn=A fsz=W jump:EXC"),
    ('none', None, None, None),
]


def run(what, seed, n):
    p = subprocess.run(['sh', os.path.join(HERE, 'run.sh'), what, str(seed), str(n)], cwd=TG,
                       capture_output=True, text=True)
    m = re.search(r'(\d+) cases: (\d+) equal, (\d+) differ', p.stdout)
    f = re.search(r'forms with differences: (.*)', p.stdout)
    if not m or re.search(r'^FAIL: \d+ cases, the reference has', p.stdout, re.M):
        return None, (p.stdout + p.stderr)[-300:]      # the run did not get to its end
    return int(m.group(3)), (f.group(1) if f else '')


missed = 0
for name, path, a, b in MUTANTS:
    if len(sys.argv) > 1 and path and sys.argv[1] not in name:
        continue
    if path:
        full = os.path.join(CORE, path)
        orig = open(full).read()
        if orig.count(a) != 1:
            sys.exit('mutant "%s": the text is there %d times' % (name, orig.count(a)))
        open(full, 'w').write(orig.replace(a, b))
    try:
        s, sf = run('sup', 1, 30)
        i, jf = run('isa', 1, 6)
    finally:
        if path:
            open(full, 'w').write(orig)
    seen = (s is None or s > 0) or (i is None or i > 0)
    if path and not seen:
        missed += 1
    if not path and seen:
        missed += 1
    print('%-74s sup %s  isa %s  %s' % (name, 'broke' if s is None else s, 'broke' if i is None else i,
                                         '' if path is None else ('caught' if seen else 'MISSED')))
    if s:
        print('      sup: ' + sf[:150])
print('missed: %d' % missed)
sys.exit(1 if missed else 0)
