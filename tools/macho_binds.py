#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Resolve Mach-O non-lazy symbol pointers (__got / __la_symbol_ptr) to names.

The Tayo binary is a classic (non-chained-fixup) arm64 Mach-O: every ObjC call
goes through the single `objc_msgSend` stub, selector in x1.  This maps
GOT slot address -> imported symbol via LC_DYSYMTAB indirect symbol table.

Usage:
  python tools/macho_binds.py             # dump all got slots
  python tools/macho_binds.py 0x10cf10600 # resolve one
  python tools/macho_binds.py --sections  # dump sections
"""
import glob
import os
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPDIR = glob.glob(os.path.join(ROOT, 'analysis', 'tayo', 'Payload', '*.app'))[0]
BIN = os.path.join(APPDIR, os.path.splitext(os.path.basename(APPDIR))[0])

data = open(BIN, 'rb').read()
u32 = lambda o: struct.unpack_from('<I', data, o)[0]
u64 = lambda o: struct.unpack_from('<Q', data, o)[0]


def parse():
    ncmds = u32(16)
    off = 32
    segs = []
    symtab = (0, 0, 0, 0)
    indirect = (0, 0)
    for _ in range(ncmds):
        cmd = u32(off)
        cmdsize = u32(off + 4)
        if cmd == 0x19:
            name = data[off + 8:off + 24].rstrip(b'\0').decode()
            vmaddr = u64(off + 24)
            vmsize = u64(off + 32)
            fileoff = u64(off + 40)
            filesize = u64(off + 48)
            nsects = u32(off + 64)
            sects = []
            so = off + 72
            for _i in range(nsects):
                sn = data[so:so + 16].rstrip(b'\0').decode()
                segn = data[so + 16:so + 32].rstrip(b'\0').decode()
                saddr = u64(so + 32)
                ssize = u64(so + 40)
                soff = u32(so + 48)
                flags = u32(so + 64)
                res1 = u32(so + 68)
                sects.append((sn, segn, saddr, ssize, soff, flags, res1))
                so += 80
            segs.append((name, vmaddr, vmsize, fileoff, filesize, sects))
        elif cmd == 0xb:
            indirect = (u32(off + 56), u32(off + 60))
        elif cmd == 0x2:
            symtab = (u32(off + 8), u32(off + 12), u32(off + 16), u32(off + 20))
        off += cmdsize
    return segs, symtab, indirect


SEGS, SYMTAB, INDIRECT = parse()
SYMOFF, NSYMS, STROFF, STRSIZE = SYMTAB
INDOFF, NINDIRECT = INDIRECT


def symname(idx):
    o = SYMOFF + idx * 16
    strx = u32(o)
    p = STROFF + strx
    z = data.index(b'\0', p)
    return data[p:z].decode('utf-8', 'replace')


def ind_name(i):
    if i >= NINDIRECT:
        return None
    idx = u32(INDOFF + i * 4)
    if idx & 0xC0000000 or idx == 0:
        return None
    return symname(idx)


BINDS = {}
for name, vmaddr, vmsize, fileoff, filesize, sects in SEGS:
    for sn, segn, saddr, ssize, soff, flags, res1 in sects:
        t = flags & 0xff
        if t in (0x6, 0x7) or sn in ('__got', '__la_symbol_ptr', '__auth_got'):
            n = ssize // 8
            for i in range(n):
                nm = ind_name(res1 + i)
                if nm:
                    BINDS[saddr + i * 8] = nm

if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == '--sections':
        for name, vmaddr, vmsize, fileoff, filesize, sects in SEGS:
            print('SEG', name, hex(vmaddr), hex(vmsize))
            for s in sects:
                print('   %-24s %-14s %#x %#x flags=%#x res1=%d' %
                      (s[0], s[1], s[2], s[3], s[5], s[6]))
    elif len(sys.argv) > 1:
        a = int(sys.argv[1], 16)
        print('%#x -> %s' % (a, BINDS.get(a)))
    else:
        for k in sorted(BINDS):
            print('%#x  %s' % (k, BINDS[k]))
