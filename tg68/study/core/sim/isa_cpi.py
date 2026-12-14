#!/usr/bin/env python3
"""Clocks per instruction of the ISA test's own instructions on the soft
core (not the harness around them): reads the bench's +trace output on
stdin. A case's instructions are those from the one after `move.w #,ccr`
(opcode $44FC, the harness's last) to the case's k_ label (the harness's
`movem.l ...,(abs).l`, opcode $48F9). Cases that took an exception are
left out. Prints the total and the ten slowest and fastest forms.

  tb_cc +img=isa.mem +trace | isa_cpi.py <build folder>
"""
import sys, os, re, collections
B = sys.argv[1]
cases = [l.rstrip('\n') for l in open(os.path.join(B, 'isa_test_cases.txt'))]
form = [c.split('|')[0].split(' ', 1)[1].strip() for c in cases]
ins = []                      # (clock, address, opcode)
for l in sys.stdin:
    if l.startswith('I '):
        f = l.split()
        ins.append((int(f[1]), int(f[2], 16), int(f[3], 16)))
exc = min((a for c, a, o in ins if o == 0x4E73), default=None)   # the handler's rte
per = collections.defaultdict(lambda: [0, 0, 0])
case = -1
i = 0
tot_c = tot_i = n_cases = 0
while i < len(ins):
    if ins[i][2] == 0x44FC:
        case += 1
        j = i + 1
        bad = False
        while j < len(ins) and ins[j][2] != 0x48F9:
            if exc is not None and exc - 16 <= ins[j][1] <= exc:
                bad = True
            j += 1
        if j < len(ins) and not bad and case < len(form):
            c, n = ins[j][0] - ins[i + 1][0], j - i - 1
            p = per[form[case]]; p[0] += c; p[1] += n; p[2] += 1
            tot_c += c; tot_i += n; n_cases += 1
        i = j
    else:
        i += 1
print('%d cases without an exception: %d instructions, %d clocks, %.2f clocks an instruction' % (n_cases, tot_i, tot_c, tot_c / max(1, tot_i)))
rows = sorted(((v[0] / v[1], k, v) for k, v in per.items() if v[1]), reverse=True)
for title, part in (('slowest forms', rows[:10]), ('fastest forms', rows[-10:])):
    print(title + ': ' + ', '.join('%s %.1f' % (k, r) for r, k, v in part))
