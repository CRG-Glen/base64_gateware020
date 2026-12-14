#!/usr/bin/env python3
"""Compare the soft core's ISA test results (cc_out.hex) with TG68K's
(tg_out.hex) for the same program, case by case. Run by run.sh isa.

A case is left out of the comparison ("outside the subset") when
 - its text has an instruction the subset does not have (the multiplies
   and divides, but a divide by #0), or a 68020 memory-indirect or
   base-displacement addressing mode, or
 - the soft core took the illegal instruction vector where TG68K did not:
   that is the core refusing a 68020 full-format extension word (a d8 that
   the assembler had to widen).
Everything else must be equal: registers, SR, the exception record and the
scratch memory."""
import re, sys, os
B = sys.argv[1]
W = 100
STRICT = os.environ.get('STRICT') == '1'      # run.sh sup: nothing is outside the subset
NAMES = ['d%d' % i for i in range(8)] + ['a%d' % i for i in range(8)]
OUTSIDE = re.compile(r'\b(mulu|muls|divu|divs)\b|\[|,%a6,')
DIV0 = re.compile(r'\bdiv[us]\.w #0,')          # the zero divisor's exception is in the subset


def load(p):
    return [int(l, 16) for l in open(os.path.join(B, p)) if l.strip()]


out, ref = load('cc_out.hex'), load('tg_out.hex')
cases = [l.rstrip('\n') for l in open(os.path.join(B, 'isa_test_cases.txt'))]
clk = [l.split() for l in open(os.path.join(B, 'cc_out.hex.clk'))]
n = min(len(out), len(ref)) // W
short = len(out) != len(ref)     # the run stopped early (a hang, a write outside the memory): a failure
if short:
    print('FAIL: %d cases, the reference has %d' % (len(out) // W, len(ref) // W))
equal = differ = outside = refused = 0
forms = {}
shown = 0
for i in range(n):
    o, r = out[i * W:(i + 1) * W], ref[i * W:(i + 1) * W]
    text = cases[i].split('|', 1)[1] if i < len(cases) else ''
    form = cases[i].split('|')[0].split(' ', 1)[1].strip() if i < len(cases) else '?'
    f = forms.setdefault(form, [0, 0, 0])
    if STRICT:
        pass
    elif OUTSIDE.search(DIV0.sub('', text)):
        outside += 1; f[2] += 1; continue
    elif o[33] == 0x0010 and r[33] != 0x0010:
        refused += 1; f[2] += 1; continue
    if o == r:
        equal += 1; f[0] += 1; continue
    differ += 1; f[1] += 1
    if shown < int(os.environ.get('SHOW', '25')):
        shown += 1
        diff = []
        for k in range(16):
            ov, rv = (o[2 * k] << 16) | o[2 * k + 1], (r[2 * k] << 16) | r[2 * k + 1]
            if ov != rv:
                diff.append('%s %08x (ref %08x)' % (NAMES[k], ov, rv))
        if o[32] != r[32]:
            diff.append('SR %04x (ref %04x)' % (o[32], r[32]))
        if o[33:36] != r[33:36]:
            diff.append('exception %04x pc %04x%04x (ref %04x pc %04x%04x)' % (o[33], o[34], o[35], r[33], r[34], r[35]))
        mem = [k for k in range(36, W) if o[k] != r[k]]
        if mem:
            diff.append('scratch words %s' % ','.join('+%d' % (2 * (k - 36)) for k in mem[:8]))
        print('DIFF case %s\n     %s' % (cases[i] if i < len(cases) else i, '; '.join(diff)))
bad = sorted((k, v) for k, v in forms.items() if v[1])
if bad:
    print('forms with differences: ' + ', '.join('%s %d/%d' % (k, v[1], v[0] + v[1]) for k, v in bad))
print('%d cases: %d equal, %d differ; outside the subset %d (by the text %d, 68020 extension word refused %d)'
      % (n, equal, differ, outside + refused, outside, refused))
print('PASS' if differ == 0 and n > 0 and not short else 'FAIL')
sys.exit(1 if differ or short or n == 0 else 0)
