#!/usr/bin/env python3
"""Microcode assembler for the compact core study (phase 3).

  python3 -I ucode/uasm.py            (from study/core)

Reads ucode/ucode.u (the micro-ops) and ucode/decode.py (the decode ROM's
rows) and writes mem/ucode.mem (1,024 x 72 bits), mem/decode.mem (1,024 x
36 bits) and mem/ucode.lst (a listing). The field layout is cc_defs.vh's.

A micro-op is one line of tokens; everything not named is 0 (do nothing).

  a=X      ALU input A: a register (EA DN AN XR XDH XDL SP MM T0..T3) or
           PC AR DIN SR ZERO DIVA R
  b=X      ALU input B: a register, or X16 X32 QK MQ DIN SZ VEC ZERO ONES
           IMM (the immediate, by the instruction's size)
  bx=R     ALU input B: register R, sign-extended if the size is word
  fn=X     ADD SUB ADDX SUBX AND OR EOR B SH MUL MULH DQL DQH MISC A INST
  mf=X     SWAP EXTW EXTL EXTB SCC BIT BCD FFO   (with fn=MISC)
  cc=X     LOGIC ARITH ARITHX ZBIT INST SHIFT CMP
  w=R.s    write the result to register R, size s (b w l i: the instruction's)
  wau=R.s  write the address unit's sum to register R
  fsz=s    the size for the flags when nothing is written
  au=B+O   address unit: base (a register, IPC AR ZERO) + offset (0 SZ -SZ
           X16 X32 D8 XN XNW DIN IR8 2 BD)
  >ar      the sum goes to AR        >pc  the sum is the next PC (redirect)
  >pc?C    redirect if condition C
  rd.s wr.s  start a read / a write (at AR, or at the sum with >ar)
  ksz=s    the size constant SZ when there is no rd/wr
  q=N      take N extension words into ext (q=EA: the EA's own)
  misc=X   SR CCR SUPER SHR SHM SHS MML MMS CACR VECK DBW MUL ...
  k=N      the constant for misc=VECK / LC_K (the next-address field)
  end      dispatch the next instruction (in the last micro-op but one)
  ret      return to the execute routine (two-word EA routines)
  jump:L   jcc:C:L   rep:C   ea:KIND:L   dsp3:L
Conditions: T CC Z N LCZ MML S MMM DBGO X32.

Directives: .org N, label:, .ea KIND MODE (the fixed EA routine slots),
.table NAME N (N two-word slots, unused ones jump to ILL), .slot K [K ...],
.endtable.
"""
import os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
F = dict(ra=(0, 3), rb=(3, 3), rw=(6, 3), rt=(9, 4), we=(13, 1), rws=(14, 1), wsz=(15, 2),
         asel=(17, 3), bsel=(20, 4), fn=(24, 4), mf=(28, 3), cc=(31, 3), aub=(34, 2), auo=(36, 4),
         aud=(40, 2), cred=(42, 1), mem=(43, 3), msz=(46, 2), q=(48, 2), seq=(50, 3), cond=(53, 4),
         next=(57, 10), misc=(67, 5))
REG = dict(EA=0, DN=1, AN=2, XR=3, XDH=(4, 0), XDL=(4, 1), XWX=(4, 2), SP=5, MM=7, T0=(6, 8), T1=(6, 9), T2=(6, 10), T3=(6, 11))
ASEL = dict(PC=1, AR=2, DIN=3, SR=4, ZERO=5, DIVA=6, R=7)
BSEL = dict(X16=1, X32=2, QK=3, MQ=4, DIN=5, SZ=6, BFM=7, VEC=8, ZERO=9, X8=10, ONES=11, IMM=12)
FN = dict(ADD=0, SUB=1, ADDX=2, SUBX=3, AND=4, OR=5, EOR=6, B=7, SH=8, MUL=9, MULH=10, DQL=11, DQH=12,
          MISC=13, A=14, INST=15)
MF = dict(SWAP=0, EXTW=1, EXTL=2, EXTB=3, SCC=4, BIT=5, BCD=6, FFO=7)
CC = dict(NONE=0, LOGIC=1, ARITH=2, ARITHX=3, ZBIT=4, INST=5, SHIFT=6, CMP=7)
AUB = dict(IPC=1, AR=2, ZERO=3)
AUO = {'0': 0, 'SZ': 1, '-SZ': 2, 'X16': 3, 'X32': 4, 'D8': 5, 'XN': 6, 'DIN': 7, 'IR8': 8, '2': 9, 'BD': 10, 'XNW': 11}
SZ = dict(b=0, w=1, l=2, i=3, B=0, W=1, L=2, I=3)
SEQ = dict(NEXT=0, JUMP=1, DSP3=2, RET=3, END=4, EA=5, JCC=6, REP=7)
COND = dict(T=0, CC=1, Z=2, N=3, LCZ=4, MML=5, S=6, MMM=7, DBGO=8, X32=9)
MISC = dict(SR=1, CCR=2, SUPER=3, IPL=4, LC_B=5, LC_K=6, SHR=7, SHM=8, MUL=9, DQH=10, DQL=11, DIV=12,
            MML=13, MMS=14, BF=15, BFO=16, BFW=17, CACR=18, VECK=19, VECT=20, VECI=21, VECD=22, SHS=23,
            DBW=24, ZST=25)
EAKIND = dict(LEA=0, ADDR=1, READ=2, JUMP=3)
EAMODE = dict(DN=0, AN=1, IND=2, POSTINC=3, PREDEC=4, D16=5, IDX=6, FULL=7, ABSW=8, ABSL=9, PC16=10, PCIDX=11, IMM=12, FULLB=13)
DEA = dict(NONE=0, ADDR=1, READ=2, JUMP=3, DISP=4, IMM=5, PRE=6, LEA=7)
MODES = dict(ALL=0, DATA=1, MEM=2, CTL=3, ALT=4, DALT=5, MALT=6, CALT=7, CALT_PD=8, CTL_PI=9, DN_CTL=10,
             DN_CALT=11, DN=12, DATA_NI=13, MEM_NI=14, DN_IMM=15)


class Err(Exception):
    pass


class Uop:
    def __init__(self, line, text):
        self.f = {}
        self.line, self.text = line, text
        self.ref = None           # label for the next-address field

    def set(self, k, v):
        if k in self.f and self.f[k] != v:
            raise Err('%s is set twice (%d, %d)' % (k, self.f[k], v))
        self.f[k] = v

    def reg(self, port, name):
        r = REG[name]
        if isinstance(r, tuple):
            self.set('rt', r[1]); r = r[0]
        self.set(port, r)

    def word(self, labels):
        if self.ref is not None:
            if self.ref not in labels:
                raise Err('no label %s' % self.ref)
            self.set('next', labels[self.ref])
        w = 0
        for k, v in self.f.items():
            lo, n = F[k]
            if not 0 <= v < (1 << n):
                raise Err('%s = %d does not fit' % (k, v))
            w |= v << lo
        return w


def parse(tok, u):
    if tok == 'end': u.set('seq', SEQ['END'])
    elif tok == 'ret': u.set('seq', SEQ['RET'])
    elif tok == 'nop': pass
    elif tok == '>ar': u.set('aud', 1)
    elif tok.startswith('>pc'):
        u.set('aud', 2)
        if tok[3:4] == '?':
            u.set('cred', 1); u.set('cond', COND[tok[4:]])
    elif tok.startswith(('rd.', 'wr.')):
        u.set('mem', 1 if tok[0] == 'r' else 2); u.set('msz', SZ[tok[3:]])
    elif ':' in tok:
        p = tok.split(':')
        if p[0] == 'jump': u.set('seq', SEQ['JUMP']); u.ref = p[1]
        elif p[0] == 'dsp3': u.set('seq', SEQ['DSP3']); u.ref = p[1]
        elif p[0] == 'jcc': u.set('seq', SEQ['JCC']); u.set('cond', COND[p[1]]); u.ref = p[2]
        elif p[0] == 'rep': u.set('seq', SEQ['REP']); u.set('cond', COND[p[1]])
        elif p[0] == 'ea': u.set('seq', SEQ['EA']); u.set('cond', EAKIND[p[1]]); u.ref = p[2]
        else: raise Err('what is %s' % tok)
    elif '=' in tok:
        k, v = tok.split('=', 1)
        if k == 'a':
            if v in REG: u.set('asel', 0); u.reg('ra', v)
            else: u.set('asel', ASEL[v])
        elif k == 'b':
            if v in REG: u.set('bsel', 0); u.reg('rb', v)
            else: u.set('bsel', BSEL[v])
        elif k == 'bx': u.set('bsel', 13); u.reg('rb', v)
        elif k == 'fn': u.set('fn', FN[v])
        elif k == 'mf': u.set('mf', MF[v])
        elif k == 'cc': u.set('cc', CC[v])
        elif k in ('w', 'wau'):
            r, s = v.split('.')
            u.set('we', 1); u.set('rws', 1 if k == 'wau' else 0); u.reg('rw', r); u.set('wsz', SZ[s])
        elif k == 'fsz': u.set('wsz', SZ[v])
        elif k == 'ksz': u.set('msz', SZ[v])
        elif k == 'au':
            m = re.match(r'(\w+)\+(.+)$', v)
            if not m: raise Err('au=BASE+OFFSET')
            base, off = m.groups()
            if base in REG: u.set('aub', 0); u.reg('ra', base)
            else: u.set('aub', AUB[base])
            u.set('auo', AUO[off])
            if off == 'XN': u.reg('rb', 'XR')
            if off == 'XNW': u.reg('rb', 'XWX')
        elif k == 'q': u.set('q', 3 if v == 'EA' else int(v))
        elif k == 'misc': u.set('misc', MISC[v])
        elif k == 'k': u.set('next', int(v, 0))
        else: raise Err('what is %s' % tok)
    else:
        raise Err('what is %s' % tok)


def assemble(path):
    rom, labels = {}, {}
    org, tab, tabend, slots, off = 0, None, 0, None, 0

    def put(at, u):
        if at >= 1024: raise Err('past the end of the ROM')
        if at in rom and not getattr(rom[at], 'filler', False):
            raise Err('address %03x is used twice' % at)
        rom[at] = u

    for n, raw in enumerate(open(path), 1):
        text = raw.split(';')[0].rstrip()
        if not text.strip(): continue
        try:
            t = text.split()
            if t[0] == '.org': org = int(t[1], 0); slots = None; continue
            if t[0] == '.ea':
                org = 0x80 + EAKIND[t[1]] * 0x20 + EAMODE[t[2]] * 2; slots = None; continue
            if t[0] == '.table':
                labels[t[1]] = org; tab = org; tabend = org + 2 * int(t[2]); slots = None
                for i in range(int(t[2])):
                    for j, txt in enumerate(('jump:ILL', 'nop')):
                        u = Uop(n, '(unused slot) ' + txt); u.filler = True
                        parse(txt, u); put(tab + 2 * i + j, u)
                continue
            if t[0] == '.slot':
                slots = [int(x, 0) for x in t[1:]]; off = 0; continue
            if t[0] == '.endtable':
                org = tabend; tab = None; slots = None; continue
            if t[0].endswith(':'):
                if t[0][:-1] in labels: raise Err('label %s twice' % t[0][:-1])
                labels[t[0][:-1]] = (tab + 2 * slots[0] + off) if slots else org; t = t[1:]
                if not t: continue
            u = Uop(n, ' '.join(t))
            for k in t: parse(k, u)
            if u.f.get('seq') == SEQ['END'] and u.f.get('q'):
                raise Err('a micro-op cannot take extension words and end the instruction')
            if slots:              # the same routine in every slot named on the .slot line
                if off >= 2: raise Err('a slot has two words')
                for s in slots:
                    if tab + 2 * s >= tabend: raise Err('no slot %d' % s)
                    put(tab + 2 * s + off, u)
                off += 1
            else:
                put(org, u); org += 1
        except (Err, KeyError, ValueError) as e:
            sys.exit('%s:%d: %s\n    %s' % (path, n, e, text.strip()))
    return rom, labels


def decode(labels):
    rows = [None] * 1024
    def row(pat, entry='ILL', ea='NONE', fn='ADD', cc='NONE', mf='SWAP', size='IR', modes='ALL', length=0,
            single=False, isingle=False, xsingle=False, fdn=False, name=''):
        pat = pat.replace(' ', '')
        assert len(pat) == 10, pat
        w = labels[entry] | DEA[ea] << 10 | FN[fn] << 13 | CC[cc] << 17 | \
            (3 if size == 'IR' else SZ[size]) << 20 | MODES[modes] << 22 | single << 27 | \
            (3 if length in ('BR', 'D6') else length) << 28 | MF[mf] << 30 | xsingle << 33 | fdn << 34 | isingle << 35
        for i in range(1024):
            b = format(i, '010b')
            if all(p in 'x' + c for p, c in zip(pat, b)):
                rows[i] = (w, name or entry)
    row('xxxxxxxxxx')
    src = open(os.path.join(HERE, 'decode.py')).read()
    exec(compile(src, 'decode.py', 'exec'), {'row': row})
    return rows


def main():
    rom, labels = assemble(os.path.join(HERE, 'ucode.u'))
    if 'ILL' not in labels: sys.exit('no ILL routine')
    fill = Uop(0, '(unused) jump:ILL'); parse('jump:ILL', fill)
    out = os.path.join(HERE, '..', 'mem')
    try:
        words = [(rom[i] if i in rom else fill).word(labels) for i in range(1024)]
    except Err as e:
        sys.exit('ucode.u: %s' % e)
    rows = decode(labels)
    open(os.path.join(out, 'ucode.mem'), 'w').write(''.join('%018x\n' % w for w in words))
    open(os.path.join(out, 'decode.mem'), 'w').write(''.join('%09x\n' % r[0] for r in rows))
    inv = {}
    for k, v in labels.items(): inv.setdefault(v, []).append(k)
    with open(os.path.join(out, 'ucode.lst'), 'w') as f:
        for i in range(1024):
            if i in rom:
                f.write('%03x %018x  %-12s %s\n' % (i, words[i], ','.join(inv.get(i, [])), rom[i].text))
    used = sum(1 for i in rom if not getattr(rom[i], 'filler', False))
    kinds = len(set(r[1] for r in rows))
    print('microcode: %d words written (%d with the unused table slots), %d of 1024 decode rows are not ILL, %d entries'
          % (used, len(rom), sum(1 for r in rows if r[1] != 'ILL'), kinds))


main()
