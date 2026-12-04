#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Find code that STORES to a target VM address (ADRP + STR/STRB/STP).

Usage: python tools/sg_strxref.py 0x10e7aa378
"""
import glob
import os
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPDIR = glob.glob(os.path.join(ROOT, 'analysis', 'tayo', 'Payload', '*.app'))[0]
BIN = os.path.join(APPDIR, os.path.splitext(os.path.basename(APPDIR))[0])

TEXT_VM, TEXT_OFF, TEXT_SIZE = 0x100000000, 0x0, 0xc96c000
d = open(BIN, 'rb').read()

SYM = {}
for line in open(os.path.join(ROOT, 'analysis', 'out', 'symbols.tsv'), encoding='utf-8'):
    p = line.rstrip('\n').split('\t')
    if len(p) < 4:
        continue
    try:
        SYM.setdefault(int(p[0], 16), p[3])
    except ValueError:
        pass


def main():
    target = int(sys.argv[1], 16)
    page = target & ~0xfff
    lo12 = target & 0xfff
    hits = []
    for off in range(0, TEXT_SIZE - 4, 4):
        w = struct.unpack_from('<I', d, off)[0]
        if (w & 0x9F000000) != 0x90000000:
            continue
        immhi = (w >> 5) & 0x7FFFF
        immlo = (w >> 29) & 0x3
        imm = (immhi << 2) | immlo
        if imm & (1 << 20):
            imm -= 1 << 21
        pc = TEXT_VM + off
        if (pc & ~0xfff) + (imm << 12) != page:
            continue
        rd = w & 0x1F
        for k in range(1, 8):
            o2 = off + 4 * k
            if o2 + 4 > TEXT_SIZE:
                break
            w2 = struct.unpack_from('<I', d, o2)[0]
            rt = w2 & 0x1F
            rn = (w2 >> 5) & 0x1F
            if rn != rd:
                continue
            # STR (unsigned offset, 64-bit) 0xF9000000
            if (w2 & 0xFFC00000) == 0xF9000000:
                if ((w2 >> 10) & 0xFFF) * 8 == lo12:
                    hits.append((pc, 'str', TEXT_VM + o2))
            # STR (32-bit) 0xB9000000
            elif (w2 & 0xFFC00000) == 0xB9000000:
                if ((w2 >> 10) & 0xFFF) * 4 == lo12:
                    hits.append((pc, 'str32', TEXT_VM + o2))
            # STRB 0x39000000
            elif (w2 & 0xFFC00000) == 0x39000000:
                if ((w2 >> 10) & 0xFFF) == lo12:
                    hits.append((pc, 'strb', TEXT_VM + o2))
            # STP 64-bit signed offset 0xA9000000
            elif (w2 & 0xFFC00000) == 0xA9000000:
                if ((w2 >> 15) & 0x7F) * 8 == lo12:
                    hits.append((pc, 'stp', TEXT_VM + o2))
    for pc, kind, at in hits:
        print('%#x  %-6s at %#x  %s' % (pc, kind, at, SYM.get(pc, '')))
    print('# %d hits' % len(hits))


if __name__ == '__main__':
    main()
