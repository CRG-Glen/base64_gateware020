#!/usr/bin/env python3
"""Convert a linked m68k ELF (built with link.ld and --emit-relocs) into an
AmigaOS hunk executable.

    elf2hunk.py input.elf output_executable

link.ld puts each kind of section at its own base address and ld keeps the
relocations (--emit-relocs), so every absolute 32-bit reference can be turned
back into a HUNK_RELOC32 entry against the hunk its symbol lives in.
PC-relative references are already resolved by ld; one that crosses hunks
cannot be relocated on the Amiga and is refused.

Output hunks, in this order, each only if not empty:
  .text      HUNK_CODE  any memory
  .data      HUNK_DATA  any memory (.rodata goes here too)
  .bss       HUNK_BSS   any memory
  .datachip  HUNK_DATA  MEMF_CHIP  (copper lists, sprites, samples, images)
  .bsschip   HUNK_BSS   MEMF_CHIP  (bitplanes, buffers the chipset reads)
"""
import struct
import sys

HUNK_HEADER, HUNK_CODE, HUNK_DATA, HUNK_BSS = 0x3F3, 0x3E9, 0x3EA, 0x3EB
HUNK_RELOC32, HUNK_END = 0x3EC, 0x3F2
MEMF_CHIP_FLAG = 1 << 30

# (ELF output section, hunk type, chip?)
LAYOUT = [
    ('.text', HUNK_CODE, False),
    ('.data', HUNK_DATA, False),
    ('.bss', HUNK_BSS, False),
    ('.datachip', HUNK_DATA, True),
    ('.bsschip', HUNK_BSS, True),
]

R_68K_NONE, R_68K_32, R_68K_16, R_68K_8 = 0, 1, 2, 3
R_68K_PC32, R_68K_PC16, R_68K_PC8 = 4, 5, 6
SHT_SYMTAB, SHT_RELA, SHT_NOBITS = 2, 4, 8
SHN_UNDEF, SHN_ABS = 0, 0xFFF1


def fail(msg):
    sys.exit('elf2hunk: ' + msg)


def read_elf(path):
    d = open(path, 'rb').read()
    if d[:4] != b'\x7fELF' or d[4] != 1 or d[5] != 2:
        fail('%s: not a 32-bit big-endian ELF' % path)
    (e_type, e_machine, _, _, _, e_shoff, _, _, _, _, e_shentsize, e_shnum,
     e_shstrndx) = struct.unpack('>HHIIIIIHHHHHH', d[16:52])
    if e_machine != 4:
        fail('not an m68k ELF')
    secs = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        f = struct.unpack('>IIIIIIIIII', d[off:off + 40])
        secs.append(dict(name_off=f[0], type=f[1], flags=f[2], addr=f[3],
                         offset=f[4], size=f[5], link=f[6], info=f[7],
                         entsize=f[9], index=i))
    strtab = secs[e_shstrndx]
    for s in secs:
        o = strtab['offset'] + s['name_off']
        s['name'] = d[o:d.index(b'\0', o)].decode()
        s['data'] = b'' if s['type'] == SHT_NOBITS else d[s['offset']:s['offset'] + s['size']]
    return secs


def symbols(secs):
    symtab = next((s for s in secs if s['type'] == SHT_SYMTAB), None)
    if symtab is None:
        fail('no symbol table (link without -s)')
    strs = secs[symtab['link']]['data']
    out = []
    data = symtab['data']
    for o in range(0, len(data), 16):
        name, value, size, info, other, shndx = struct.unpack('>IIIBBH', data[o:o + 16])
        out.append(dict(name=strs[name:strs.index(b'\0', name)].decode(),
                        value=value, shndx=shndx))
    return out


def main():
    if len(sys.argv) != 3:
        fail('usage: elf2hunk.py input.elf output')
    secs = read_elf(sys.argv[1])
    syms = symbols(secs)
    by_name = {s['name']: s for s in secs}

    # which ELF sections become hunks, and their hunk numbers
    hunks = []
    for name, htype, chip in LAYOUT:
        s = by_name.get(name)
        if s is not None and s['size'] > 0:
            hunks.append(dict(sec=s, type=htype, chip=chip,
                              data=bytearray(s['data']), relocs={}))
    known = {name for name, _, _ in LAYOUT}
    for s in secs:
        if s['flags'] & 2 and s['size'] > 0 and s['name'] not in known:  # SHF_ALLOC
            fail('section %s is not placed by link.ld' % s['name'])
    hunk_of_shndx = {h['sec']['index']: n for n, h in enumerate(hunks)}

    for rs in secs:
        if rs['type'] != SHT_RELA:
            continue
        target_sec = secs[rs['info']]
        if target_sec['index'] not in hunk_of_shndx:
            continue  # relocations for debug sections
        hn = hunk_of_shndx[target_sec['index']]
        h = hunks[hn]
        base = target_sec['addr']
        for o in range(0, len(rs['data']), 12):
            r_offset, r_info, r_addend = struct.unpack('>IIi', rs['data'][o:o + 12])
            rtype, rsym = r_info & 0xFF, r_info >> 8
            sym = syms[rsym]
            where = r_offset - base
            if rtype == R_68K_NONE:
                continue
            if sym['shndx'] == SHN_UNDEF:
                fail('undefined symbol %s' % sym['name'])
            if rtype in (R_68K_PC32, R_68K_PC16, R_68K_PC8):
                if sym['shndx'] != SHN_ABS and sym['shndx'] != target_sec['index']:
                    fail('PC-relative reference from %s to %s (%s) crosses hunks'
                         % (target_sec['name'], sym['name'], secs[sym['shndx']]['name']))
                continue
            if rtype != R_68K_32:
                if sym['shndx'] == SHN_ABS:
                    continue
                fail('relocation type %d to %s at %s+0x%x cannot be relocated'
                     % (rtype, sym['name'], target_sec['name'], where))
            if sym['shndx'] == SHN_ABS:
                continue  # absolute value, e.g. a hardware address
            if sym['shndx'] not in hunk_of_shndx:
                fail('reference to %s in section %s which is not a hunk'
                     % (sym['name'], secs[sym['shndx']]['name']))
            tn = hunk_of_shndx[sym['shndx']]
            tbase = hunks[tn]['sec']['addr']
            if h['type'] == HUNK_BSS:
                fail('relocation inside a BSS section')
            val = struct.unpack('>I', h['data'][where:where + 4])[0]
            struct.pack_into('>I', h['data'], where, (val - tbase) & 0xFFFFFFFF)
            h['relocs'].setdefault(tn, []).append(where)

    out = bytearray()
    w = lambda *v: out.extend(struct.pack('>%dI' % len(v), *v))
    w(HUNK_HEADER, 0, len(hunks), 0, len(hunks) - 1)
    for h in hunks:
        nlongs = (h['sec']['size'] + 3) // 4
        h['nlongs'] = nlongs
        w(nlongs | (MEMF_CHIP_FLAG if h['chip'] else 0))
    for h in hunks:
        if h['type'] == HUNK_BSS:
            w(HUNK_BSS, h['nlongs'])
        else:
            data = bytes(h['data']) + b'\0' * (h['nlongs'] * 4 - len(h['data']))
            w(h['type'], h['nlongs'])
            out.extend(data)
            if h['relocs']:
                w(HUNK_RELOC32)
                for tn in sorted(h['relocs']):
                    offs = sorted(h['relocs'][tn])
                    w(len(offs), tn, *offs)
                w(0)
        w(HUNK_END)
    open(sys.argv[2], 'wb').write(out)
    desc = ', '.join('%s %d' % (h['sec']['name'], h['sec']['size']) for h in hunks)
    print('%s: %d bytes (%s)' % (sys.argv[2], len(out), desc))


if __name__ == '__main__':
    main()
