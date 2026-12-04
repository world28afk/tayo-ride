#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Robust ARM64 xref finder for the 升仕智能 binary.

Finds ADRP+ADD / ADRP+LDR references to a target address, plus raw pointer
references stored in __DATA_CONST/__DATA.  Works directly on the Mach-O file
so it does not depend on the mojibake path baked into tools/disas.py.
"""
import os
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(ROOT, 'analysis', 'tayo', 'Payload', '升仕智能.app', '升仕智能')

TEXT_VM, TEXT_OFF, TEXT_SIZE = 0x100000000, 0x0, 0xc96c000
DC_VM, DC_OFF, DC_SIZE = 0x10c96c000, 0xc96c000, 0x5a0000
DATA_VM, DATA_OFF, DATA_SIZE = 0x10cf0c000, 0xcf0c000, 0x1e94000

_data = None


def data():
    global _data
    if _data is None:
        _data = open(BIN, 'rb').read()
    return _data


def off_of(addr):
    for vm, off, size in ((TEXT_VM, TEXT_OFF, TEXT_SIZE),
                          (DC_VM, DC_OFF, DC_SIZE),
                          (DATA_VM, DATA_OFF, DATA_SIZE)):
        if vm <= addr < vm + size:
            return off + (addr - vm)
    return None


def addr_of(off):
    for vm, o, size in ((TEXT_VM, TEXT_OFF, TEXT_SIZE),
                        (DC_VM, DC_OFF, DC_SIZE),
                        (DATA_VM, DATA_OFF, DATA_SIZE)):
        if o <= off < o + size:
            return vm + (off - o)
    return None


def cstr(addr, n=160):
    o = off_of(addr)
    if o is None:
        return None
    b = data()[o:o + n]
    z = b.find(b'\0')
    if z >= 0:
        b = b[:z]
    try:
        s = b.decode('utf-8')
    except Exception:
        return None
    if s and all(32 <= ord(c) < 127 for c in s):
        return s
    return None


def find_code_xrefs(target):
    """Return list of (insn_addr, kind, extra) referencing target."""
    d = data()
    hits = []
    page = target & ~0xfff
    lo12 = target & 0xfff
    for off in range(0, TEXT_SIZE - 4, 4):
        w = struct.unpack_from('<I', d, off)[0]
        if (w & 0x9F000000) != 0x90000000:  # ADRP
            continue
        immhi = (w >> 5) & 0x7FFFF
        immlo = (w >> 29) & 0x3
        imm = (immhi << 2) | immlo
        if imm & (1 << 20):
            imm -= 1 << 21
        pc = TEXT_VM + off
        tgt_page = (pc & ~0xfff) + (imm << 12)
        if tgt_page != page:
            continue
        rd = w & 0x1F
        # scan next 6 instructions
        for k in range(1, 7):
            o2 = off + 4 * k
            if o2 + 4 > TEXT_SIZE:
                break
            w2 = struct.unpack_from('<I', d, o2)[0]
            # ADD (immediate, 64-bit): 0x91000000 mask 0x7F800000
            if (w2 & 0x7F800000) == 0x11000000 and ((w2 >> 5) & 0x1F) == rd:
                imm12 = (w2 >> 10) & 0xFFF
                shift = (w2 >> 22) & 0x3
                val = imm12 << (12 if shift == 1 else 0)
                if val == lo12:
                    hits.append((pc, 'add', rd, TEXT_VM + o2))
            # LDR (unsigned offset, 64-bit): 0xF9400000 mask 0xFFC00000
            elif (w2 & 0xFFC00000) == 0xF9400000 and ((w2 >> 5) & 0x1F) == rd:
                imm12 = (w2 >> 10) & 0xFFF
                if imm12 * 8 == lo12:
                    hits.append((pc, 'ldr', rd, TEXT_VM + o2))
            # LDRB
            elif (w2 & 0xFFC00000) == 0x39400000 and ((w2 >> 5) & 0x1F) == rd:
                imm12 = (w2 >> 10) & 0xFFF
                if imm12 == lo12:
                    hits.append((pc, 'ldrb', rd, TEXT_VM + o2))
    return hits


def find_ptr_xrefs(target):
    d = data()
    needle = struct.pack('<Q', target)
    hits = []
    start = 0
    while True:
        i = d.find(needle, start)
        if i < 0:
            break
        a = addr_of(i)
        if a:
            hits.append((i, a))
        start = i + 1
        if len(hits) > 60:
            break
    return hits


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print('usage: mgw_xref.py 0xADDR | -s "string"')
        sys.exit(1)
    if sys.argv[1] == '-s':
        s = sys.argv[2].encode()
        i = data().find(s)
        if i < 0:
            print('string not found')
            sys.exit(1)
        target = addr_of(i)
        print('string "%s" file=0x%x vm=0x%x' % (sys.argv[2], i, target))
    else:
        target = int(sys.argv[1], 16)
    print('--- code xrefs')
    for pc, kind, rd, at in find_code_xrefs(target):
        print('  0x%x %s (at 0x%x)' % (pc, kind, at))
    print('--- pointer xrefs')
    for fo, a in find_ptr_xrefs(target):
        print('  file=0x%x vm=0x%x' % (fo, a))
