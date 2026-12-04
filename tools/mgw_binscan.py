#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Scan the decrypted 升仕智能 Mach-O for mgw/mgs related strings and map to VM addresses."""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PAYLOAD = os.path.join(ROOT, 'analysis', 'tayo', 'Payload')
APP = '升仕智能.app'
BIN = '升仕智能'

SEGS = [
    ('__TEXT', 0x100000000, 0xc96c000, 0x0),
    ('__DATA_CONST', 0x10c96c000, 0x5a0000, 0xc96c000),
    ('__DATA', 0x10cf0c000, 0x1e94000, 0xcf0c000),
    ('__LLVM_COV', 0x10eda0000, 0x54000, 0xdcf8000),
]


def path():
    return os.path.join(PAYLOAD, APP, BIN)


def addr_of(off):
    for name, vm, size, foff in SEGS:
        if foff <= off < foff + size:
            return vm + (off - foff)
    return None


def off_of(addr):
    for name, vm, size, foff in SEGS:
        if vm <= addr < vm + size:
            return foff + (addr - vm)
    return None


def main():
    pats = sys.argv[1:]
    if not pats:
        pats = ['x-mgs-encryption', 'mgw.htm', 'ALIPUBF8E25C4190939',
                'com.tayo.msbox.login', 'x-content-encoding', 'mgss',
                'x-mgs', 'sign', 'workspaceid', 'yw_1222']
    data = open(path(), 'rb').read()
    for pat in pats:
        b = pat.encode()
        hits = []
        start = 0
        while True:
            i = data.find(b, start)
            if i < 0:
                break
            hits.append(i)
            start = i + 1
            if len(hits) > 40:
                break
        print('=== %-28s hits=%d' % (pat, len(hits)))
        for i in hits[:40]:
            a = addr_of(i)
            ctx = data[max(0, i - 24):i + 96]
            printable = ''.join(chr(c) if 32 <= c < 127 else '.' for c in ctx)
            print('  file=0x%08x vm=%s  %s' % (i, ('0x%x' % a) if a else '?', printable))


if __name__ == '__main__':
    main()
