#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Find code that references a given VM address (adrp/add|ldr|str pairs).

Usage:
  python tools/sg_refs.py 0x10e7aa378
  python tools/sg_refs.py 0x10e7aa378 --wide    # also adrp+ldr/str with disp
"""
import glob
import os
import struct
import sys

from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM
from capstone.arm64 import ARM64_OP_REG, ARM64_OP_IMM, ARM64_OP_MEM

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPDIR = glob.glob(os.path.join(ROOT, 'analysis', 'tayo', 'Payload', '*.app'))[0]
BIN = os.path.join(APPDIR, os.path.splitext(os.path.basename(APPDIR))[0])

TEXT_VM, TEXT_OFF, TEXT_SIZE = 0x100015c40, 0x15c40, 0xa60b118
_f = open(BIN, 'rb')
_f.seek(TEXT_OFF)
CODE = _f.read(TEXT_SIZE)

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
    md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
    md.detail = True
    hits = []
    last_adrp = {}
    for ins in md.disasm(CODE, TEXT_VM):
        if ins.mnemonic == 'adrp':
            r = ins.operands[0].reg
            last_adrp[r] = ins.operands[1].imm
            continue
        if not ins.operands:
            continue
        # add xD, xS, #imm   /  ldr/str xD, [xS, #imm]
        if ins.mnemonic in ('add', 'ldr', 'str', 'ldrb', 'strb', 'ldrsw', 'ldrh', 'strh', 'ldrsb'):
            base = None
            disp = 0
            if ins.mnemonic == 'add' and len(ins.operands) == 3 and ins.operands[2].type == ARM64_OP_IMM:
                base = ins.operands[1].reg
                disp = ins.operands[2].imm
            elif len(ins.operands) >= 2 and ins.operands[1].type == ARM64_OP_MEM:
                base = ins.operands[1].mem.base
                disp = ins.operands[1].mem.disp
            if base in last_adrp and last_adrp[base] + disp == target:
                hits.append((ins.address, ins.mnemonic, ins.op_str))
        # a register that got the page also gets reused; drop stale entries on writes
        if ins.operands and ins.operands[0].type == ARM64_OP_REG and ins.mnemonic not in ('cmp', 'tst'):
            last_adrp.pop(ins.operands[0].reg, None)
    for a, m, o in hits:
        print('%#x  %-6s %s   %s' % (a, m, o, SYM.get(a, '')))
    print('# %d hits' % len(hits))


if __name__ == '__main__':
    main()
