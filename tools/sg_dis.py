#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Static disassembly harness for the Tayo (com.tayo.msbox) arm64 main binary.

Focus: mPaaS SecurityGuard sign path.
Usage:
  python tools/sg_dis.py disas 0x104917490 [count]
  python tools/sg_dis.py hexdump 0x10b5a8340 64
  python tools/sg_dis.py sym <substring>
  python tools/sg_dis.py fn <addr>      # guess function bounds via symbol table
"""
import glob
import os
import re
import struct
import sys

from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPDIR = glob.glob(os.path.join(ROOT, 'analysis', 'tayo', 'Payload', '*.app'))[0]
BIN = os.path.join(APPDIR, os.path.splitext(os.path.basename(APPDIR))[0])

# Mach-O arm64 segments (verified earlier by tools/macho_info.py)
SEGS = [
    ('__TEXT', 0x100000000, 0x0c96c000, 0x0, 0x0c96c000),
    ('__DATA_CONST', 0x10c96c000, 0x05a0000, 0x0c96c000, 0x05a0000),
    ('__DATA', 0x10cf0c000, 0x1e94000, 0x0cf0c000, 0x0dec000),
    ('__LLVM_COV', 0x10eda0000, 0x54000, 0x0dcf8000, 0x4000),
    ('__LINKEDIT', 0x10edf4000, 0x89c0000, 0x0dcfc000, 0x89be420),
]

_f = open(BIN, 'rb')


def seg_of(addr):
    for name, vm, vsize, off, fsize in SEGS:
        if vm <= addr < vm + vsize:
            return name, vm, vsize, off, fsize
    return None


def read_at(addr, n=256):
    s = seg_of(addr)
    if not s:
        return b''
    name, vm, vsize, off, fsize = s
    n = min(n, vm + vsize - addr)
    d = addr - vm
    if d >= fsize:
        return bytes(n)
    got = min(n, fsize - d)
    _f.seek(off + d)
    b = _f.read(got)
    if got < n:
        b += bytes(n - got)
    return b


def u64(addr):
    b = read_at(addr, 8)
    return struct.unpack('<Q', b)[0] if len(b) == 8 else None


def u32(addr):
    b = read_at(addr, 4)
    return struct.unpack('<I', b)[0] if len(b) == 4 else None


def cstr(addr, maxlen=512):
    b = read_at(addr, maxlen)
    z = b.find(b'\0')
    if z >= 0:
        b = b[:z]
    try:
        return b.decode('utf-8')
    except Exception:
        return None


SYMS = []
_exact = {}
if os.path.exists(os.path.join(ROOT, 'analysis', 'out', 'symbols.tsv')):
    for line in open(os.path.join(ROOT, 'analysis', 'out', 'symbols.tsv'), encoding='utf-8'):
        p = line.rstrip('\n').split('\t')
        if len(p) < 4:
            continue
        try:
            a = int(p[0], 16)
        except ValueError:
            continue
        SYMS.append((a, p[3]))
        _exact.setdefault(a, p[3])
SYMS.sort()
_ADDRS = [a for a, _ in SYMS]


def sym_at(a, tol=0):
    if a in _exact:
        return _exact[a]
    if not _ADDRS:
        return None
    lo, hi = 0, len(_ADDRS) - 1
    best = None
    while lo <= hi:
        mid = (lo + hi) // 2
        if _ADDRS[mid] <= a:
            best = _ADDRS[mid]
            lo = mid + 1
        else:
            hi = mid - 1
    if best is not None and a - best <= tol:
        return _exact[best]
    return None


def next_sym(a):
    if not _ADDRS:
        return a + 0x1000
    lo, hi = 0, len(_ADDRS) - 1
    r = a + 0x2000
    while lo <= hi:
        mid = (lo + hi) // 2
        if _ADDRS[mid] <= a:
            lo = mid + 1
        else:
            r = _ADDRS[mid]
            hi = mid - 1
    return r


def pretty(name):
    if name.startswith('_objc_msgSend$'):
        return 'msg:' + name[len('_objc_msgSend$'):].replace('.island', '')
    return name


def objc_sel_target(reg, base):
    """Given adrp/add pair, resolve an Objective-C selector / cstring / selref."""
    # selref -> pointer to selector string
    p = u64(reg)
    if p and 0x100000000 <= p < 0x120000000:
        s = cstr(p, 200)
        if s:
            return s
    s = cstr(reg, 200)
    if s:
        return s
    return None


def disas(a, limit=4000, end=None):
    size = (end - a) if end else min(max(next_sym(a) - a, 4), 0x10000)
    code = read_at(a, size)
    md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
    md.detail = True
    out = []
    regs = {}
    last_adrp = {}
    for ins in md.disasm(code, a):
        txt = '%#x: %-8s %s' % (ins.address, ins.mnemonic, ins.op_str)
        if ins.mnemonic == 'adrp':
            m = re.match(r'x(\d+), #(-?0x[0-9a-f]+)$', ins.op_str)
            if m:
                regs['x' + m.group(1)] = int(m.group(2), 16)
                last_adrp['x' + m.group(1)] = ins.address
        elif ins.mnemonic in ('add', 'ldr') and ins.op_str:
            m = re.match(r'(x\d+), (x\d+), #(0x[0-9a-f]+)$', ins.op_str)
            if m and ins.mnemonic == 'add':
                b = regs.get(m.group(2))
                if b is not None:
                    regs[m.group(1)] = b + int(m.group(3), 16)
            # ldr xN, [xM, #imm]
            m = re.match(r'(x\d+), \[(x\d+)(?:, #(0x[0-9a-f]+))?\]$', ins.op_str)
            if m and ins.mnemonic == 'ldr':
                b = regs.get(m.group(2))
                if b is not None:
                    off = int(m.group(3), 16) if m.group(3) else 0
                    regs[m.group(1)] = u64(b + off)
        elif ins.mnemonic == 'bl':
            m = re.match(r'#(0x[0-9a-f]+)$', ins.op_str)
            if m:
                tgt = int(m.group(1), 16)
                s = sym_at(tgt)
                if s:
                    txt += '   -> ' + pretty(s)
        elif ins.mnemonic == 'b' and ins.op_str.startswith('#'):
            tgt = int(ins.op_str[1:], 16)
            s = sym_at(tgt)
            if s:
                txt += '   -> ' + pretty(s)
        # annotate adrp/add target with string/sel
        if ins.mnemonic in ('add', 'ldr', 'ldrb', 'str', 'strb', 'ldrsw') and ins.op_str:
            m = re.search(r'\[?(x\d+)(?:, #(0x[0-9a-f]+))?\]?$', ins.op_str)
        # show resolved string when a register gets a data address
        if ins.mnemonic == 'add' and len(ins.operands) == 3:
            m = re.match(r'(x\d+), (x\d+), #(0x[0-9a-f]+)$', ins.op_str)
            if m and m.group(1) in regs:
                tgt = regs[m.group(1)]
                if 0x10b000000 <= tgt < 0x120000000:
                    s = cstr(tgt, 120)
                    if s:
                        txt += '   ; "%s"' % s.replace('\n', '\\n')
                    else:
                        p = u64(tgt)
                        if p:
                            s2 = cstr(p, 120)
                            if s2:
                                txt += '   ; *->"%s"' % s2.replace('\n', '\\n')
        if ins.mnemonic == 'ldr' and ins.op_str and '#' in ins.op_str:
            m = re.match(r'(x\d+), \[(x\d+), #(0x[0-9a-f]+)\]$', ins.op_str)
            if m:
                tgt = regs.get(m.group(1))
                if tgt and 0x10b000000 <= tgt < 0x120000000:
                    s = cstr(tgt, 120)
                    if s:
                        txt += '   ; "%s"' % s.replace('\n', '\\n')
        out.append(txt)
        if len(out) >= limit:
            out.append('... (truncated)')
            break
    return out


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return
    cmd = sys.argv[1]
    if cmd == 'disas':
        a = int(sys.argv[2], 16)
        n = int(sys.argv[3]) if len(sys.argv) > 3 else 400
        print('\n'.join(disas(a, n)))
    elif cmd == 'hexdump':
        a = int(sys.argv[2], 16)
        n = int(sys.argv[3]) if len(sys.argv) > 3 else 128
        b = read_at(a, n)
        for i in range(0, len(b), 16):
            chunk = b[i:i + 16]
            hx = ' '.join('%02x' % c for c in chunk)
            asc = ''.join(chr(c) if 32 <= c < 127 else '.' for c in chunk)
            print('%#x  %-47s  %s' % (a + i, hx, asc))
    elif cmd == 'sym':
        pat = sys.argv[2].lower()
        seen = set()
        for a, n in SYMS:
            if pat in n.lower() and (a, n) not in seen:
                seen.add((a, n))
                print('%#x  %s' % (a, n))
    elif cmd == 'fn':
        a = int(sys.argv[2], 16)
        print('sym_at:', sym_at(a, 0x1000))
        print('next_sym:', hex(next_sym(a)))
    elif cmd == 'ptr':
        a = int(sys.argv[2], 16)
        n = int(sys.argv[3]) if len(sys.argv) > 3 else 16
        for i in range(n):
            v = u64(a + i * 8)
            s = sym_at(v) if v else None
            print('%#x -> %#x %s' % (a + i * 8, v or 0, pretty(s) if s else ''))
    else:
        print('unknown cmd')


if __name__ == '__main__':
    main()
