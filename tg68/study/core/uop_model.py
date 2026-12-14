#!/usr/bin/env python3
"""Study, phase 1: the paper model behind ARCH.md's clock estimates.

  VLFLAGS=-DOPHIST sh sim/run.sh bench c > c.log
  python3 sim/ophist.py < c.log | python3 study/core/uop_model.py

Reads ophist.py's table (bench c's instruction mix on TG68K) and prints,
per kind, the compact core's estimated micro-ops and clocks under three
models, then the totals against TG68K's measured clocks. With "op" as the
argument it prints the same for bench op's list (TG68K's numbers are the
ones measured on 14 December 2026, v2.2).

The models (ARCH.md, "Clock model"):
  A  as designed: a data-cache read is address, one wait, use (3 clocks);
     a store 2; a taken branch or jump refills in 3 clocks; shifts 2.
  B  cautious: one more clock on every read, store and refill; shifts 3
     (DSP shifter or a registered barrel).
  C  B plus one lost clock on every instruction (the dispatch overlap
     does not work at all).
Nothing here is measured on the new core: phase 2 and 3 replace it.
"""
import sys

TAKEN = 1527 / 2268          # bench c, tb_top's "speculative branches" line
N_MOVEM = 3.6                # registers per movem, from TG68K's steps (5.62 = 2 + n)

# kind: (micro-ops, clocks A, clocks B)
ONE = (1, 1, 1)
LOAD = (2, 3, 4)
STORE = (1, 2, 3)
K = {
 'bcc': (1, 4 * TAKEN + (1 - TAKEN), 5 * TAKEN + (1 - TAKEN)),
 'bra': (1, 4, 5), 'bsr': (2, 4, 6), 'jsr': (2, 4, 6), 'jmp': (1, 4, 5),
 'rts': (3, 6, 8), 'rtd': (3, 6, 8), 'dbcc': (2, 4, 5),
 'move.b mem->reg': LOAD, 'move.w mem->reg': LOAD, 'move.l mem->reg': LOAD,
 'movea.l mem': LOAD, 'movea.w mem': LOAD,
 'move.b reg->mem': STORE, 'move.w reg->mem': STORE, 'move.l reg->mem': STORE,
 'move.b #->mem': STORE, 'move.w #->mem': STORE, 'move.l #->mem': STORE,
 'move.b mem->mem': (2, 4, 6), 'move.w mem->mem': (2, 4, 6), 'move.l mem->mem': (2, 4, 6),
 'addq mem': (4, 6, 8), 'subq mem': (4, 6, 8),      # bench c's are 7 TG68K steps: a long mode
 'add mem->Dn': LOAD, 'sub mem->Dn': LOAD, 'cmp mem->Dn': LOAD, 'and mem->Dn': LOAD, 'or mem->Dn': LOAD,
 'lea idx(An)': (2, 2, 2), 'lea abs.l': ONE, 'lea d16(An)': ONE, 'pea': (2, 2, 3),
 'shift reg': (2, 2, 3),
 'mul.l': (6, 8, 10),                                # bench c's are 5 TG68K steps: a memory operand
 'movem regs->mem': (2 + N_MOVEM, 2 + 2 * N_MOVEM, 2 + 3 * N_MOVEM),
 'movem mem->regs': (2 + N_MOVEM, 3 + 2 * N_MOVEM, 3 + 3 * N_MOVEM),
}
for k in ('addq reg', 'subq reg', 'add reg->Dn', 'cmp reg->Dn', 'and reg->Dn', 'sub reg->Dn',
          'or reg->Dn', 'moveq', 'adda reg', 'suba reg', 'adda #', 'move.l reg->reg',
          'move.w reg->reg', 'move.b reg->reg', 'movea.l reg', 'movea.w reg', 'extb', 'ext',
          'andi reg', 'eori reg', 'ori reg', 'clr reg', 'tst reg', 'scc', 'subx', 'addx',
          'move.l #->reg', 'move.w #->reg', 'move.b #->reg', 'nop', 'swap'):
    K[k] = ONE
UNKNOWN = (3, 5, 7)

OP = [  # bench op: name, instructions, TG68K clocks (measured), 68020 cache case (MC68020UM section 8), uops, A, B
 ('nop', 1, 4.00, 2, 1, 1, 1), ('move.l d6,d1', 1, 4.00, 2, 1, 1, 1), ('moveq #5,d1', 1, 4.00, 2, 1, 1, 1),
 ('add.l d2,d1', 1, 4.00, 2, 1, 1, 1), ('addq.l #1,d1', 1, 4.00, 2, 1, 1, 1), ('cmp.l d2,d1', 1, 4.00, 2, 1, 1, 1),
 ('tst.l d1', 1, 4.69, 2, 1, 1, 1), ('swap d1', 1, 5.75, 4, 1, 1, 1), ('ext.l d1', 1, 4.00, 4, 1, 1, 1),
 ('st d1', 1, 4.00, 4, 1, 1, 1), ('btst #3,d1', 1, 8.00, 4, 1, 1, 2),
 ('lsl.l #1,d1', 1, 4.00, 4, 2, 2, 3), ('lsl.l #8,d1', 1, 4.00, 4, 2, 2, 3), ('asr.l #8,d1', 1, 4.00, 8, 2, 2, 3),
 ('rol.l #8,d1', 1, 4.00, 8, 2, 2, 3), ('lsl.l d3,d1', 1, 4.00, 6, 2, 2, 3),
 ('bfextu d6{4:8},d1', 1, 12.00, 8, 4, 4, 6),
 ('mulu.w d2,d1', 1, 4.00, 27, 2, 2, 3), ('muls.w d2,d1', 1, 4.00, 27, 2, 2, 3),
 ('mulu.l d2,d1', 1, 8.00, 43, 4, 4, 5), ('muls.l d2,d1', 1, 8.00, 43, 5, 5, 6),
 ('divu.w d2,d1', 1, 36.00, 44, 20, 20, 22), ('divs.w d2,d1', 1, 36.00, 56, 23, 23, 25),
 ('divu.l d2,d1', 1, 64.00, 78, 37, 37, 39), ('divs.l d2,d1', 1, 64.00, 90, 40, 40, 42),
 ('move.l (a0),d1', 1, 9.00, 6, 2, 3, 4), ('move.w (a0),d1', 1, 9.00, 6, 2, 3, 4),
 ('move.l 4(a0),d1', 1, 13.00, 7, 2, 3, 4), ('move.l (a0,d3.w*4),d1', 1, 13.00, 9, 3, 4, 5),
 ('move.l $08020100,d1', 1, 14.00, 6, 2, 3, 4), ('move.l #imm32,d1', 1, 9.00, 6, 1, 1, 1),
 ('add.l (a0),d1', 1, 9.00, 6, 2, 3, 4),
 ('move.l d1,(a0)', 1, 8.44, 4, 1, 2, 3), ('move.w d1,(a0)', 1, 8.31, 4, 1, 2, 3), ('clr.l (a0)', 1, 17.12, 6, 1, 2, 3),
 ('move.l (a0),4(a0)', 1, 17.00, 9, 2, 4, 6), ('addq.l #1,(a0)', 1, 17.00, 8, 2, 4, 6),
 ('lea 4(a0),a1', 1, 8.00, 4, 1, 1, 1),
 ('push + pop long', 2, 17.88, 11, 3, 5, 7), ('link + unlk', 2, 25.00, 11, 6, 7, 9),
 ('movem.l 15 regs out + in', 2, 170.69, 127, 34, 65, 95),
 ('bra.s over a nop', 1, 8.00, 6, 1, 4, 5), ('beq.s (not taken)', 1, 8.00, 4, 1, 1, 1),
 ('bne.s taken', 1, 8.00, 6, 1, 4, 5), ('bsr.s + rts + bra.s', 3, 33.00, 23, 6, 14, 19),
 ('jsr (a2) + rts', 2, 25.00, 17, 5, 10, 14), ('dbra (taken)', 1, 12.00, 6, 2, 4, 5),
]


def op():
    print('%-26s %7s %7s %6s %6s %6s %6s' % ('bench op', 'TG68K', '68020', 'uops', 'A', 'B', 'C'))
    for n, i, tg, m, u, a, b in OP:
        print('%-26s %7.2f %7d %6d %6d %6d %6d' % (n, tg, m, u, a, b, b + i))


def mix():
    rows = []
    for l in sys.stdin:
        f = l.split()
        if len(f) < 7 or not f[-1].endswith('%'):
            continue
        kind = ' '.join(f[:-6])
        rows.append((kind, int(f[-6]), int(f[-3])))
    if not rows:
        print('no ophist table on stdin'); sys.exit(1)
    N = sum(r[1] for r in rows); TG = sum(r[2] for r in rows)
    tu = ta = tb = 0.0; unknown = []
    print('%-22s %6s %7s %6s %6s %6s %8s %8s' % ('kind', 'count', 'TG ck/i', 'uops', 'A', 'B', 'A total', 'B total'))
    for kind, n, ck in rows:
        if kind not in K:
            unknown.append(kind)
        u, a, b = K.get(kind, UNKNOWN)
        tu += u * n; ta += a * n; tb += b * n
        print('%-22s %6d %7.1f %6.1f %6.1f %6.1f %8.0f %8.0f' % (kind, n, ck / n, u, a, b, a * n, b * n))
    tc = tb + N
    print('\n%d instructions; TG68K %d clocks (%.2f each)' % (N, TG, TG / N))
    print('micro-ops: %.0f (%.2f each)' % (tu, tu / N))
    for name, t in (('A', ta), ('B', tb), ('C', tc)):
        print('model %s: %.0f clocks (%.2f each), %.2fx TG68K\'s clocks, TG68K/new = %.2f' % (name, t, t / N, t / TG, TG / t))
    print('stop test (new > 1.30x TG68K at the same clock): limit %.2f clocks each' % (1.3 * TG / N))
    if unknown:
        print('kinds without an entry (taken as %s): %s' % (UNKNOWN, ', '.join(unknown)))


if sys.argv[1:] == ['op']:
    op()
else:
    mix()
