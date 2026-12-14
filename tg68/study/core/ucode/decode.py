# The decode ROM's rows for ucode.u (read by uasm.py). One row per value
# of opcode[15:6]; a pattern is those ten bits, x for either; later rows
# replace earlier ones. Everything not named here is ILL.
#   row(pattern, entry, ea=, fn=, cc=, mf=, size=, modes=, length=,
#       single=, isingle=, xsingle=, fdn=)
# ea, modes: see cc_seq.v. fn, cc, mf: what the routine's "INST" means.
ALL3 = dict(single=1, isingle=1, xsingle=1)
SIZES = (('00', 'B'), ('01', 'W'), ('10', 'L'))

# ---- MOVE, MOVEA: 00ss rrr mmm
for ss, sz in (('01', 'B'), ('11', 'W'), ('10', 'L')):
    P = '00' + ss
    m = dict(ea='READ', size=sz, modes='DATA' if sz == 'B' else 'ALL')
    row(P + 'xxx000', 'MOVE_DN', **m, **ALL3)
    if sz != 'B':
        row(P + 'xxx001', 'MOVEA', fn='MISC' if sz == 'W' else 'A', mf='EXTL', **m, **ALL3)
    row(P + 'xxx010', 'MOVE_IND', **m, **ALL3)
    row(P + 'xxx011', 'MOVE_PI', **m)
    row(P + 'xxx100', 'MOVE_PD', **m, **ALL3)
    row(P + 'xxx101', 'MOVE_D16', length=1, single=1, xsingle=1, **m)
    row(P + 'xxx110', 'MOVE_IDX', length=1, **m)
    row(P + '000111', 'MOVE_AW', length=1, single=1, xsingle=1, **m)
    row(P + '001111', 'MOVE_AL', length=2, single=1, xsingle=1, **m)

# ---- immediates: 0000 ooo0 ss
for ooo, fn, cc in (('000', 'OR', 'LOGIC'), ('001', 'AND', 'LOGIC'), ('010', 'SUB', 'ARITH'),
                    ('011', 'ADD', 'ARITH'), ('101', 'EOR', 'LOGIC')):
    for ss, sz in SIZES:
        # ORI, ANDI, EORI: a byte to CCR, a word to SR (ea IMMS: #imm as the destination)
        row('0000' + ooo + '0' + ss, 'ALUI', ea='IMMS' if cc == 'LOGIC' and sz != 'L' else 'IMM', fn=fn, cc=cc,
            size=sz, modes='DALT', length=2 if sz == 'L' else 1, single=1, xsingle=1)
for ss, sz in SIZES:
    row('00001100' + ss, 'CMPI', ea='IMM', size=sz, modes='DATA_NI', length=2 if sz == 'L' else 1,
        single=1, xsingle=1)

# ---- line 4
row('0100xxx110', 'CHK', ea='READ', size='W', modes='DATA')
row('0100xxx100', 'CHK', ea='READ', size='L', modes='DATA')
row('0100000011', 'MOVE_SR', ea='ADDR', size='W', modes='DALT', single=1, xsingle=1, priv=1)
row('0100001011', 'MOVE_FCCR', ea='ADDR', size='W', modes='DALT', single=1, xsingle=1)
row('0100011011', 'MOVE_TSR', ea='READ', size='W', modes='DATA', priv=1)
row('0100010011', 'MOVE_CCR', ea='READ', size='W', modes='DATA', **ALL3)
for ss, sz in SIZES:
    row('01000010' + ss, 'CLR', ea='ADDR', size=sz, modes='DALT', single=1, xsingle=1)
    row('01001010' + ss, 'TST', ea='READ', size=sz, modes='ALL', **ALL3)
row('0100100001', 'SWAP_PEA', ea='ADDR', size='L', modes='DN_CTL', single=1, xsingle=1)
row('0100100010', 'MVMS', ea='DISP', size='W', fn='MISC', mf='EXTW', single=1)    # EXT.W, MOVEM.W
row('0100100011', 'MVMS', ea='DISP', size='L', fn='MISC', mf='EXTL', single=1)    # EXT.L, MOVEM.L
row('0100110000', 'MULL', ea='IMM', size='L', modes='DN_IMM', length=1)
row('0100110010', 'MVML', ea='DISP', size='W')
row('0100110011', 'MVML', ea='DISP', size='L')
row('0100xxx111', 'ILL', ea='LEA', size='L', modes='CTL', name='LEA')
row('0100100111', 'EXTB', ea='LEA', size='L', modes='DN_CTL', single=1, name='LEA/EXTB')
row('0100111001', 'T4E', ea='DISP', length='D6')
row('0100111010', 'JSR', ea='PRE', size='L', modes='CTL')
row('0100111011', 'ILL', ea='JUMP', size='L', modes='CTL', name='JMP')

# ---- ADDQ, SUBQ, Scc, DBcc: 0101 qqq d ss
for ss, sz in SIZES:
    row('0101xxx0' + ss, 'ADDQ', ea='READ', fn='ADD', cc='ARITH', size=sz, modes='ALT', single=1, xsingle=1)
    row('0101xxx1' + ss, 'ADDQ', ea='READ', fn='SUB', cc='ARITH', size=sz, modes='ALT', single=1, xsingle=1)
row('0101xxxx11', 'SCC', ea='DISP', size='B', fdn=1, single=1)

# ---- branches, MOVEQ
row('0110xxxxxx', 'BCC', length='BR', single=1)
row('01100001xx', 'BSR', length='BR')
row('0111xxx0xx', 'MOVEQ', size='L', single=1)

# ---- lines 8, 9, B, C, D
for line, fn, cc, src, mem, mm in (('1000', 'OR', 'LOGIC', 'DATA', 'ALU_MEM', 'MALT'),
                                   ('1001', 'SUB', 'ARITH', 'ALL', 'SUB_MEM', 'DALT'),
                                   ('1100', 'AND', 'LOGIC', 'DATA', 'ALU_MEM', 'MALT'),
                                   ('1101', 'ADD', 'ARITH', 'ALL', 'ADD_MEM', 'DALT')):
    for ss, sz in SIZES:
        row(line + 'xxx0' + ss, 'ALU_DN', ea='READ', fn=fn, cc=cc, size=sz,
            modes='DATA' if sz == 'B' else src, **ALL3)
        row(line + 'xxx1' + ss, mem, ea='READ', fn=fn, cc=cc, size=sz, modes=mm, single=1, xsingle=1)
for line, fn in (('1001', 'SUB'), ('1101', 'ADD')):
    row(line + 'xxx011', 'ADDA', ea='READ', fn=fn, size='W', modes='ALL', **ALL3)
    row(line + 'xxx111', 'ADDA', ea='READ', fn=fn, size='L', modes='ALL', **ALL3)
for ss, sz in SIZES:
    row('1011xxx0' + ss, 'CMP_DN', ea='READ', size=sz, modes='DATA' if sz == 'B' else 'ALL', **ALL3)
    row('1011xxx1' + ss, 'EOR_MEM', ea='READ', size=sz, modes='DALT', single=1, xsingle=1)
row('1011xxx011', 'CMPA', ea='READ', size='W', modes='ALL', **ALL3)
row('1011xxx111', 'CMPA', ea='READ', size='L', modes='ALL', **ALL3)

# ---- shifts: 1110 ccc d ss i kk rrr (register), 1110 0kk d 11 <ea> (memory)
for ss, sz in SIZES:
    row('1110xxxx' + ss, 'SHIFT', ea='DISP', size=sz, fdn=1)
row('11100xxx11', 'SHIFTM', ea='READ', size='W', modes='MALT')

# ---- lines A and F: their own vectors
row('1010xxxxxx', 'LINEA')
row('1111xxxxxx', 'LINEF')
row('1111xxx100', 'CPSAVE', ea='DISP')
row('1111xxx101', 'CPREST', ea='DISP')
row('1111001101', 'CPREST12', ea='DISP')
row('1111010101', 'CPREST12', ea='DISP')

# ---- DIVU.W, DIVS.W: the zero divisor's exception only (the divider is stage A2)
row('1000xxxx11', 'DIVW', ea='READ', size='W', modes='DATA')
