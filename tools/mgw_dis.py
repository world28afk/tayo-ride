#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Disassemble a range of the 升仕智能 binary with symbol/string annotation."""
import bisect
import os
import re
import sys

from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mgw_xref as X

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SYMS = os.path.join(ROOT, 'analysis', 'out', 'symbols.tsv')

_syms = None
_exact = None
_addrs = None


def syms():
    global _syms, _exact, _addrs
    if _syms is None:
        _syms = []
        for line in open(SYMS, encoding='utf-8'):
            p = line.rstrip('\n').split('\t', 3)
            if len(p) < 4:
                continue
            try:
                _syms.append((int(p[0], 16), p[3]))
            except Exception:
                pass
        _syms.sort()
        _exact = {}
        for a, n in _syms:
            _exact.setdefault(a, n)
        _addrs = [a for a, _ in _syms]
    return _syms


def sym_at(a, tol=0x20):
    syms()
    i = bisect.bisect_right(_addrs, a) - 1
    if i >= 0 and a - _addrs[i] <= tol:
        return _exact[_addrs[i]]
    return None


def containing(a):
    syms()
    i = bisect.bisect_right(_addrs, a) - 1
    if i >= 0:
        return _addrs[i], _exact[_addrs[i]]
    return None, None


def disas(a, count=200):
    md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
    code = X.data()[X.off_of(a):X.off_of(a) + count * 4]
    regs = {}
    for ins in md.disasm(code, a):
        txt = '%#x: %-8s %s' % (ins.address, ins.mnemonic, ins.op_str)
        m = re.match(r'x(\d+), #(0x[0-9a-f]+)$', ins.op_str)
        if ins.mnemonic == 'adrp' and m:
            regs['x' + m.group(1)] = int(m.group(2), 16)
        elif ins.mnemonic == 'add':
            m2 = re.match(r'x(\d+), x(\d+), #(0x[0-9a-f]+)$', ins.op_str)
            if m2 and ('x' + m2.group(2)) in regs:
                tgt = regs['x' + m2.group(2)] + int(m2.group(3), 16)
                regs['x' + m2.group(1)] = tgt
                s = X.cstr(tgt, 120)
                if s:
                    txt += '   ; "%s"' % s
                else:
                    sn = sym_at(tgt)
                    if sn:
                        txt += '   ; &%s' % sn
        elif ins.mnemonic == 'bl':
            m3 = re.match(r'#(0x[0-9a-f]+)$', ins.op_str)
            if m3:
                tgt = int(m3.group(1), 16)
                sn = sym_at(tgt, 0x40)
                if sn:
                    txt += '   -> %s' % sn
        print(txt)


if __name__ == '__main__':
    start = int(sys.argv[1], 16)
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 120
    f, name = containing(start)
    print('# containing: %s @ %s' % (name, hex(f) if f else '?'))
    disas(start, n)
