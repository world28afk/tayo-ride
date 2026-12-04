#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Find BL callers of an address (works for objc_msgSend islands too)."""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mgw_xref as X
import mgw_dis as D

TEXT_VM, TEXT_SIZE = 0x100000000, 0xc96c000


def callers(target):
    d = X.data()
    hits = []
    for off in range(0, TEXT_SIZE - 4, 4):
        w = struct.unpack_from('<I', d, off)[0]
        if (w & 0xFC000000) != 0x94000000:
            continue
        imm = w & 0x03FFFFFF
        if imm & 0x02000000:
            imm -= 0x04000000
        if TEXT_VM + off + imm * 4 == target:
            hits.append(TEXT_VM + off)
    return hits


if __name__ == '__main__':
    t = int(sys.argv[1], 16)
    hs = callers(t)
    print('callers of 0x%x: %d' % (t, len(hs)))
    for h in hs:
        f, n = D.containing(h)
        print('  0x%x  in %s (0x%x)' % (h, n, f))
