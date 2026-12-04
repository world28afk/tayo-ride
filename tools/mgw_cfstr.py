#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Find constant-string objects by content and report code xrefs."""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mgw_xref as X

DC_VM, DC_OFF, DC_SIZE = 0x10c96c000, 0xc96c000, 0x5a0000
DATA_VM, DATA_OFF, DATA_SIZE = 0x10cf0c000, 0xcf0c000, 0x1e94000


def find_cfstrings(text):
    d = X.data()
    out = []
    for vm, off, size in ((DC_VM, DC_OFF, DC_SIZE), (DATA_VM, DATA_OFF, DATA_SIZE)):
        for i in range(off, off + size - 32, 8):
            flags = struct.unpack_from('<Q', d, i + 8)[0]
            if flags not in (0x7c8, 0x7d0):
                continue
            ptr, ln = struct.unpack_from('<QQ', d, i + 16)
            if ln != len(text) or not (0x100000000 <= ptr < 0x120000000):
                continue
            s = X.cstr(ptr, len(text) + 4)
            if s == text:
                out.append((vm + (i - off), i))
    return out


if __name__ == '__main__':
    for t in sys.argv[1:]:
        hits = find_cfstrings(t)
        print('== "%s": %d CFString objects' % (t, len(hits)))
        for va, fo in hits:
            xr = X.find_code_xrefs(va)
            print('   obj=0x%x file=0x%x xrefs=%s' % (va, fo, [hex(a) for a, *_ in xr][:8]))
