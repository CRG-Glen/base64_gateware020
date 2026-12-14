#!/usr/bin/env python3
"""bench op for the soft core: tg68/sim/gen_op.py's list without the
instructions the subset does not have, the same program around them.

  gen_op_cc.py <gen_op.py> asm                 writes test_op.s
  gen_op_cc.py <gen_op.py> report [tg table]   reads the bench's OPMARK lines;
       with TG68K's table (the output of `sh sim/run.sh bench op`) it
       prints TG68K's clocks beside the soft core's
"""
import sys, re
src = open(sys.argv[1]).read()
ns = {}
exec(src.split("if sys.argv[1:] == ['asm']")[0], ns)
OUT = re.compile(r'\b(st|btst|bfextu|mulu\.w|muls\.w|divu|divs|link|unlk)\b')
ns['T'] = T = [t for t in ns['T'] if not any(OUT.search(l) for l in t[1])]
if sys.argv[2] == 'asm':
    ns['asm']()
    sys.exit(0)
REPS = ns['REPS']
m = [l.split()[1:] for l in sys.stdin if l.startswith('OPMARK')]
n = len(T) + 1
if len(m) != 2 * n:
    sys.exit('bench op: expected %d markers, saw %d' % (2 * n, len(m)))
m = [(int(c), int(s)) for _, c, s in m[n:]]
d = {name: (m[i + 1][0] - m[i][0], m[i + 1][1] - m[i][1]) for i, (name, lines, setup) in enumerate(T)}
tg = {}
if len(sys.argv) > 3:
    try:
        for l in open(sys.argv[3]):
            f = l.rstrip().rsplit(None, 2)
            if len(f) == 3 and re.match(r'^\d+\.\d\d$', f[1]):
                tg[f[0].strip()] = float(f[1])
    except FileNotFoundError:
        pass
e = d['(empty)']
print('marker to marker with nothing between: %d clocks' % e[0])
print('%-28s %8s %8s %7s' % ('clocks per instruction', 'soft', 'TG68K', 'ratio'))
ts = tt = 0.0
for name, lines, setup in T[1:]:
    c = d[name][0] - e[0]
    if setup:
        c -= d[setup][0] - e[0]
    c /= REPS
    t = tg.get(name)
    if t:
        ts += c; tt += t
    print('%-28s %8.2f %8s %7s' % (name, c, '%.2f' % t if t else '', '%.2f' % (c / t) if t else ''))
if tt:
    print('%-28s %8.2f %8.2f %7.2f' % ('sum of the list', ts, tt, ts / tt))
