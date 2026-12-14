#!/usr/bin/env python3
"""Stage A1 of the compact core: the supervisor and exception test.

tg68/sim/gen_isa.py runs everything in supervisor mode with one handler
that records two words, so it cannot show the two stacks, privilege, the
frames' contents, trace, RTE's formats or MOVEC. This generator makes a
program of the same shape (same memory map, same result blocks, so
tb_isa.sv runs it on TG68K and cc_cmp.py compares) whose cases do.

  python3 gen_sup.py [--seed 1] [--n 10] [--out isa_test.s] [--only kind,kind]

What a case records, on top of gen_isa's block (D0-D7, A0-A7, SR, the last
exception's vector word and stacked PC, the 128 scratch bytes):
  - every exception's frame goes into a log in the scratch area, 16 bytes
    an entry from $6040, four entries, then round again: SR, PC, the
    format word, the long after it (the instruction's address in a format
    $2 frame, otherwise what the stack held), and USP as the handler saw it;
  - $603C: USP at the end of the case;
  - $6038: $A17E if the vector came from the second table (VBR moved).
Handlers: every vector goes to exc, which logs and returns to the case's
end in supervisor mode with T clear; vector 9 (trace) goes to exc_tr,
which logs and returns to where it came from. The case's end puts VBR
back to 0 and CACR to 1.
User stack $7E00, supervisor stack $7F00, the second vector table $5000.
"""
import argparse, random, collections

ap = argparse.ArgumentParser()
ap.add_argument('--seed', type=int, default=1)
ap.add_argument('--out', default='isa_test.s')
ap.add_argument('--n', type=int, default=10)
ap.add_argument('--only', default='')
ap.add_argument('--no-chk', action='store_true', help='leave CHK and the divide by zero out')
args = ap.parse_args()
R = random.Random(args.seed)

SCR, SZ = 0x6000, 128
RES, BLK = 0x200000, 200
EDGE = [0, 1, 2, 0x7F, 0x80, 0xFF, 0x7FFF, 0x8000, 0xFFFF, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF]
CC = ['t', 'f', 'hi', 'ls', 'cc', 'cs', 'ne', 'eq', 'vc', 'vs', 'pl', 'mi', 'ge', 'lt', 'gt', 'le']


def rnd32():
    return R.choice(EDGE) if R.random() < 0.3 else R.getrandbits(32)


def dreg():
    return '%%d%d' % R.randrange(8)


def areg():
    return '%%a%d' % R.randrange(4)


class Case:
    def __init__(self):
        self.d = [rnd32() for _ in range(8)]
        self.a = [SCR + 2 * R.randrange(24) for _ in range(4)] + [rnd32() for _ in range(3)]
        self.ccr = R.randrange(32)
        self.pat = bytearray(R.getrandbits(8) for _ in range(SZ))
        self.lines = []


def to_user(c):
    """lines that leave supervisor mode (S = 0, T = 0), either way"""
    sr = R.randrange(32) | R.choice([0, 0x0700, 0x0300, 0x4000, 0x1000])
    if R.random() < 0.5:
        return ['move.w #0x%04x,%%sr' % sr]
    return ['move.w #0x%04x,-(%%sp)' % R.choice([0, 0x0080, 0x00FC]), 'pea 7f', 'move.w #0x%04x,-(%%sp)' % sr, 'rte', '7:']


def trapcc_words():
    k = R.randrange(3)
    op = 0x50F8 | (R.randrange(16) << 8)
    if k == 0:
        return '.word 0x%04x' % (op | 4)
    if k == 1:
        return '.word 0x%04x,0x%04x' % (op | 2, R.getrandbits(16))
    return '.word 0x%04x,0x%04x,0x%04x' % (op | 3, R.getrandbits(16), R.getrandbits(16))


def an_exception(c):
    """one instruction that may take an exception, any mode"""
    k = R.randrange(9 if EXTRA else 7)
    if k == 0:
        return ['trap #%d' % R.randrange(16)]
    if k == 1:
        return ['trapv']
    if k == 2:
        return [trapcc_words()]
    if k == 3:
        return ['illegal']
    if k == 4:
        return ['.word 0x%04x' % (0xA000 | R.getrandbits(12))]
    if k == 5:
        return ['.word 0x%04x' % (0xF000 | R.getrandbits(12))]
    if k == 6:
        return ['.word 0x%04x' % R.choice([0x4AFB, 0x4E7F, 0x4E78, 0x00FC, 0x0AFC, 0x4E7C, 0x06FC])]   # more illegal ones
    if k == 7:
        return [chk(c)]
    return [div0(c)]


def chk(c):
    sz = R.choice('wl')
    r = R.randrange(8)
    m = 0xFFFF if sz == 'w' else 0xFFFFFFFF
    v = R.choice([0, 1, 5, 100, 0x7FFF, 0x8000, 0xFFFF, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, R.getrandbits(32)])
    b = R.choice([v, (v + 1) & m, (v - 1) & m, 0, 0x7FFF, 0x8000, m, R.getrandbits(32) & m])
    b &= m
    c.d[r] = (c.d[r] & ~m) | (v & m) if R.random() < 0.8 else v
    k = R.randrange(3)
    if k == 0:
        return 'chk.%s #0x%x,%%d%d' % (sz, b, r)
    if k == 1:
        s = R.choice([x for x in range(6) if x != r])     # not D6: the cases put A7 there
        c.d[s] = b | (R.getrandbits(16) << 16 if sz == 'w' else 0)
        return 'chk.%s %%d%d,%%d%d' % (sz, s, r)
    off = 2 * R.randrange(8)
    c.pat[off:off + 4] = ((b << 16) if sz == 'w' else b).to_bytes(4, 'big')
    return 'chk.%s (0x%x).w,%%d%d' % (sz, SCR + off, r)


def div0(c):
    op = R.choice(['divu', 'divs'])
    k = R.randrange(3)
    if k == 0:
        return '%s.w #0,%s' % (op, dreg())
    if k == 1:
        s, r = R.sample(range(6), 2)
        c.d[s] = R.getrandbits(16) << 16
        return '%s.w %%d%d,%%d%d' % (op, s, r)
    off = 2 * R.randrange(8)
    c.pat[off:off + 2] = b'\0\0'
    return '%s.w (0x%x).w,%s' % (op, SCR + off, dreg())


MARK = 'addq.l #1,%a6'     # runs only if the instruction before it did not trap; no flags
FORMS = collections.OrderedDict()


def form(name):
    def reg(f):
        FORMS[name] = f
        return f
    return reg


@form('sr write')
def f(c):
    """MOVE to SR and the immediates to SR, staying in supervisor mode, T clear"""
    k = R.randrange(6)
    v = 0x2000 | (R.getrandbits(16) & 0x7FFF)
    if k == 0:
        return ['move.w #0x%04x,%%sr' % v]
    if k == 1:
        r = R.randrange(8); c.d[r] = (c.d[r] & 0xFFFF0000) | v
        return ['move.w %%d%d,%%sr' % r]
    if k == 2:
        off = 2 * R.randrange(16); c.pat[off:off + 2] = v.to_bytes(2, 'big')
        return ['move.w %s,%%sr' % R.choice(['(0x%x).w' % (SCR + off), '(%d,%%a0)' % (SCR + off - c.a[0])])]
    if k == 3:
        return ['andi.w #0x%04x,%%sr' % (0x2000 | R.getrandbits(16))]
    if k == 4:
        return ['ori.w #0x%04x,%%sr' % (R.getrandbits(16) & 0x7FFF)]
    return ['eori.w #0x%04x,%%sr' % (R.getrandbits(16) & 0x5FFF)]


@form('sr read')
def f(c):
    pre = ['move.w #0x%04x,%%sr' % (0x2000 | (R.getrandbits(16) & 0x57FF))] if R.random() < 0.5 else []
    k = R.randrange(6)
    return pre + [['move.w %sr,%d1', 'move.w %sr,(%a1)', 'move.w %sr,-(%a2)', 'move.w %ccr,%d2', 'move.w %ccr,(%a0)+',
                   'move.w %%ccr,(0x%x).w' % (SCR + 2 * R.randrange(16))][k]]


@form('ccr write')
def f(c):
    k = R.randrange(5)
    v = R.getrandbits(8)
    if k == 0:
        return ['move.w #0x%04x,%%ccr' % R.getrandbits(16)]
    if k == 1:
        return ['move.w %s,%%ccr' % dreg()]
    return ['%s.b #0x%02x,%%ccr' % (['andi', 'ori', 'eori'][k - 2], v)]


PRIV = ['move.w #0x2700,%sr', 'move.w %d0,%sr', 'move.w (%a0),%sr', 'move.w %sr,%d1', 'move.w %sr,(%a1)',
        'andi.w #0xFFFF,%sr', 'ori.w #0x0700,%sr', 'eori.w #0x2000,%sr', 'move.l %a1,%usp', 'move.l %usp,%a2',
        'rte', 'reset', 'stop #0x2700', 'movec %d0,%vbr', 'movec %vbr,%d1', 'movec %cacr,%d0', 'movec %a3,%usp',
        '.word 0x4E7A,0x0FFF', '.word 0x4E7B,0x1234']


npriv = -1


@form('user privileged')
def f(c):
    """a privileged instruction in user mode: the privilege violation, on the supervisor stack"""
    global npriv
    npriv += 1                        # each one in turn, so a short run has them all
    return to_user(c) + ['move.l %sp,%d6', PRIV[npriv % len(PRIV)], MARK]


@form('user allowed')
def f(c):
    """what user mode may do with the flags, and its own stack"""
    body = R.choice([['move.w %ccr,%d1'], ['andi.b #0x%02x,%%ccr' % R.getrandbits(8)], ['ori.b #0x%02x,%%ccr' % R.getrandbits(8)],
                     ['eori.b #0x%02x,%%ccr' % R.getrandbits(8)], ['move.w #0x%04x,%%ccr' % R.getrandbits(16)],
                     ['move.l %d0,-(%sp)', 'move.w %d1,-(%sp)', 'move.l 2(%sp),%d5'], ['pea (%a0)', 'move.l (%sp)+,%d5'],
                     ['bsr.s 5f', 'bra.s 6f', '5: move.l (%sp),%d5', 'rts', '6:'], ['lea -20(%sp),%sp', 'move.l %sp,%d5']])
    return to_user(c) + body + ['move.l %sp,%d6', 'trap #%d' % R.randrange(16)]


@form('user exception')
def f(c):
    """an exception out of user mode: the frame is on the supervisor stack, A7 changes"""
    push = ['move.l %d1,-(%sp)'] if R.random() < 0.3 else []
    return to_user(c) + push + ['move.l %sp,%d6'] + an_exception(c) + [MARK, 'trap #14']


@form('supervisor exception')
def f(c):
    """the same in supervisor mode: the frame's contents"""
    pre = ['move.w #0x%04x,%%sr' % (0x2000 | (R.getrandbits(16) & 0x5700) | R.randrange(32))] if R.random() < 0.5 else []
    push = ['move.l %d1,-(%sp)'] if R.random() < 0.3 else []
    return pre + push + an_exception(c) + [MARK]


@form('rte')
def f(c):
    """RTE from frames built by hand: every format number, to either mode"""
    fmt = R.choice([0, 0, 2, 2, 2] + list(range(16)))
    word = (fmt << 12) | (R.getrandbits(12) & 0xFFC)
    user = R.random() < 0.5
    sr = (0 if user else 0x2000) | (R.getrandbits(16) & 0x5700) | R.randrange(32)
    l = ['move.l #0x%08x,-(%%sp)' % R.getrandbits(32), 'move.l #0x%08x,-(%%sp)' % R.getrandbits(32)]
    l += ['move.w #0x%04x,-(%%sp)' % word, 'pea 7f', 'move.w #0x%04x,-(%%sp)' % sr, 'rte', MARK, '7: move.l %sp,%d6']
    if user:
        l += ['trap #13']
    return l


SIMPLE = ['addq.l #1,%d0', 'moveq #5,%d1', 'nop', 'move.l %d2,(%a0)', 'add.w (%a1),%d3', 'lea 4(%a2),%a3', 'tst.l %d4',
          'move.l %d0,-(%sp)', 'move.l (%sp),%d5', 'swap %d2', 'lsl.l #3,%d3', 'move.w %ccr,%d4', 'ori.b #0x10,%ccr']


def traced(c, user):
    """a few instructions that run with T set; every kind of control flow"""
    l = []
    for _ in range(R.randint(1, 3)):
        k = R.randrange(12)
        if k < 5:
            l += [R.choice(SIMPLE)]
        elif k == 5:
            l += ['b%s.s 4f' % R.choice(CC[2:] + ['ra']), 'addq.l #1,%d6', '4:']
        elif k == 6:
            l += ['bsr.s 5f', 'bra.s 6f', '5: addq.l #1,%d5', 'rts', '6:']
        elif k == 7:
            l += ['lea 4f(%pc),%a3', 'jmp (%a3)', 'addq.l #1,%d6', '4:']
        elif k == 8:
            l += ['trapv'] if R.random() < 0.5 else [trapcc_words()]
        elif k == 9:
            l += ['move.w %%d%d,%%ccr' % R.randrange(8)]
        elif k == 10 and not user:
            l += [R.choice(['ori.w #0x0700,%sr', 'andi.w #0xF8FF,%sr', 'move.w %sr,%d5', 'move.l %a0,%usp', 'eori.w #0x4000,%sr'])]
        else:
            l += ['moveq #3,%d5', '4: addq.l #1,%d6', 'dbra %d5,4b'] if R.random() < 0.3 else ['st %d5']
    return l


@form('trace')
def f(c):
    """T set by MOVE to SR, by RTE or by the immediates; the trace frames in the log"""
    user = R.random() < 0.4
    sr = 0x8000 | (0 if user else 0x2000) | R.randrange(32) | R.choice([0, 0x4000, 0x0700])
    k = R.randrange(3)
    if user or k == 0:
        l = ['clr.w -(%sp)', 'pea 7f', 'move.w #0x%04x,-(%%sp)' % sr, 'rte', '7:']
    elif k == 1:
        l = ['move.w #0x%04x,%%sr' % sr]
    else:
        l = ['ori.w #0x%04x,%%sr' % (0x8000 | R.randrange(32))]
    l += traced(c, user)
    end = R.randrange(6)
    if user:
        end = R.choice([0, 1, 2])
    if end == 0:
        l += ['trap #%d' % R.randrange(16)]
    elif end == 1:
        l += [R.choice(['illegal', '.word 0xA000', '.word 0xF123'])]
    elif end == 2:
        l += ['move.w #0x2700,%sr'] if not user else ['reset']
    elif end == 3:
        l += ['andi.w #0x7FFF,%sr', 'addq.l #1,%d7']
    elif end == 4:
        l += ['eori.w #0x8000,%sr', 'addq.l #1,%d7']
    else:
        l += ['move.w #0x%04x,-(%%sp)' % R.choice([0, 0x2000]), 'pea 8f', 'move.w #0x2000,-(%sp)', 'rte', '8: addq.l #1,%d7']
    return l


CREGS = ['sfc', 'dfc', 'cacr', 'usp', 'vbr', 'caar', 'msp', 'isp']


@form('movec')
def f(c):
    k = R.randrange(8)
    rn = lambda: R.choice(['%%d%d' % R.randrange(8), '%%a%d' % R.randrange(7)])
    if k < 4:                         # write, read back
        cr = R.choice(CREGS)
        l = ['movec %s,%%%s' % (rn(), cr), 'movec %%%s,%s' % (cr, rn())]
        if cr == 'vbr':
            l[0] = 'movec %s,%%vbr' % rn()
            l = ['lea 0x5000,%a5', 'movec %a5,%vbr', 'movec %%vbr,%s' % rn()] + an_exception(c) + [MARK]
        if cr == 'usp':
            l += ['move.l %%usp,%%a%d' % R.randrange(7)]
        return l
    if k == 4:                        # read only
        return ['movec %%%s,%s' % (R.choice(CREGS), rn())]
    if k == 5:                        # a number TG68K has not got: illegal instruction
        return ['.word 0x%04x,0x%04x' % (R.choice([0x4E7A, 0x4E7B]), (R.randrange(16) << 12) | R.choice([3, 4, 5, 8, 0x805, 0x806, 0x807, 0x808, 0x400, 0xFFF, 0x802 | 0x100])), MARK]
    if k == 6:
        return ['movec %sp,%caar', 'movec %usp,%sp', 'move.l %sp,%d6', 'lea 0x7F00,%sp']
    return ['move.l %s,%%usp' % areg(), 'move.l %%usp,%%a%d' % R.randrange(7), 'movec %%usp,%s' % dreg()]


@form('rtr rtd')
def f(c):
    if R.random() < 0.5:
        return ['pea 3f', 'move.w #0x%x,-(%%sp)' % R.getrandbits(16), 'rtr', MARK, '3:']
    return ['move.l #0x11223344,-(%sp)', 'pea 3f', 'rtd #%d' % R.choice([4, 8, -4, 0, 100]), MARK, '3:']


EXTRA = not args.no_chk     # CHK and the divide by zero, also in an_exception
if EXTRA:

    @form('chk')
    def f(c):
        pre = to_user(c) if R.random() < 0.2 else []
        return pre + [chk(c), MARK] + (['trap #11'] if pre else [])

    @form('div0')
    def f(c):
        pre = to_user(c) if R.random() < 0.2 else []
        return pre + [div0(c), MARK] + (['trap #11'] if pre else [])

# ---- the program -----------------------------------------------------------------
cases = []
count = collections.Counter()
ONLY = [p for p in args.only.split(',') if p]
for name, f in FORMS.items():
    if ONLY and not any(name.startswith(p) for p in ONLY):
        continue
    for _ in range(args.n):
        c = Case()
        c.lines = f(c)
        c.name = name
        cases.append(c)
        count[name] += 1

LOG = '''        move.l  %a0,-(%sp)
        move.l  %a1,-(%sp)
        movea.l (0x7F90).l,%a0
        move.l  8(%sp),(%a0)+
        move.l  12(%sp),(%a0)+
        move.l  16(%sp),(%a0)+
        move.l  %usp,%a1
        move.l  %a1,(%a0)+
        cmpa.l  #0x6080,%a0
        bcs.s   1f
        lea     0x6040,%a0
1:      move.l  %a0,(0x7F90).l
        movea.l (%sp)+,%a1
        movea.l (%sp)+,%a0'''

o = []
w = o.append
w('| isa_test.s -- made by study/core/sim/gen_sup.py --seed %d --n %d: do not edit' % (args.seed, args.n))
w('        .org 0')
w('        .long 0x00007F00, start')
for v in range(2, 256):
    w('        .long %s' % ('exc_tr' if v == 9 else 'exc'))
w('        .org 0x400')
w('start:  jmp     main')
w('        .org 0x5000')
for v in range(256):
    w('        .long %s' % ('exc_tr' if v == 9 else 'exc_alt'))
w('        .org 0x10000')
w('main:   moveq   #1,%d0')
w('        movec   %d0,%cacr')
for i, c in enumerate(cases):
    res = RES + BLK * i
    w('| case %d: %s' % (i, c.name))
    w('c_%d:    move.l  #%d,(0x3FFFF8).l' % (i, i))
    w('        move.w  #0x2700,%sr')
    w('        lea     pat_%d,%%a0' % i)
    w('        lea     0x%x,%%a1' % SCR)
    w('        moveq   #%d,%%d0' % (SZ // 4 - 1))
    w('1:      move.l  (%a0)+,(%a1)+')
    w('        dbra    %d0,1b')
    w('        clr.w   (0x7F80).l')
    w('        clr.l   (0x7F82).l')
    w('        move.l  #k_%d,(0x7F86).l' % i)
    w('        move.l  #0x6040,(0x7F90).l')
    w('        lea     0x7E00,%a0')
    w('        move.l  %a0,%usp')
    w('        lea     0x7F00,%sp')
    w('        movem.l reg_%d,%%d0-%%d7/%%a0-%%a6' % i)
    w('        move.w  #0x%x,%%ccr' % c.ccr)
    for l in c.lines:
        if l[:2] in ('3:', '4:', '5:', '6:', '7:', '8:') and len(l) == 2:
            w(l)
        else:
            w('        ' + l + ('            | case %d' % i) if not l[:2].endswith(':') else l)
    w('k_%d:    movem.l %%d0-%%d7/%%a0-%%a7,(0x%x).l' % (i, res))
    w('        move.w  %%sr,(0x%x).l' % (res + 64))
    w('        move.w  (0x7F80).l,(0x%x).l' % (res + 66))
    w('        move.l  (0x7F82).l,(0x%x).l' % (res + 68))
    w('        move.l  %usp,%a0')
    w('        move.l  %a0,(0x603C).l')
    w('        moveq   #0,%d0')
    w('        movec   %d0,%vbr')
    w('        moveq   #1,%d0')
    w('        movec   %d0,%cacr')
    w('        lea     0x%x,%%a0' % SCR)
    w('        lea     0x%x,%%a1' % (res + 72))
    w('        moveq   #%d,%%d0' % (SZ // 4 - 1))
    w('1:      move.l  (%a0)+,(%a1)+')
    w('        dbra    %d0,1b')
w('        move.l  #%d,(0x3FFFF8).l' % len(cases))
w('        move.l  #0x600DC0DE,(0x3FFFF0).l')
w('done:   bra.s   done')
w('| every exception but trace: log the frame, record the vector word and the')
w('| stacked PC, return to the case\'s k_ label in supervisor mode, T clear')
w('exc_alt: move.w #0xA17E,(0x6038).l')
w('exc:')
w(LOG)
w('        move.w  6(%sp),(0x7F80).l')
w('        move.l  2(%sp),(0x7F82).l')
w('        move.l  (0x7F86).l,2(%sp)')
w('        andi.w  #0x7FFF,(%sp)')
w('        ori.w   #0x2000,(%sp)')
w('        rte')
w('| trace: log the frame and go on')
w('exc_tr:')
w(LOG)
w('        rte')
w('        .balign 4')
for i, c in enumerate(cases):
    w('reg_%d:  .long %s' % (i, ','.join('0x%08x' % v for v in c.d + c.a)))
    w('pat_%d:  .byte %s' % (i, ','.join(str(b) for b in c.pat)))
open(args.out, 'w').write('\n'.join(o) + '\n')
open(args.out.replace('.s', '_cases.txt'), 'w').write(
    '\n'.join('%d %s | %s' % (i, c.name, ' ; '.join(c.lines)) for i, c in enumerate(cases)) + '\n')
print('%d cases, %d forms' % (len(cases), len(FORMS)))
assert len(cases) * BLK <= 0x1FFFF0, 'too many cases for the result area'
print(', '.join('%s %d' % kv for kv in sorted(count.items())))
