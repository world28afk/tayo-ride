#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Tiny ARM64 symbolic tracer for SecurityGuard's flattened control flow.

The SG static lib compiles every function with a computed-goto dispatcher:

    adr   x4, #L
    ldrsw x26, #M          ; 32-bit literal embedded right after the br
    mov   x22, #A
    eor   x26, x26, x22
    mov   x2, #B
    eor   x26, x26, x2
    ldrsw x3, [x11]        ; stack slot set earlier (opaque constant)
    add   x26, x26, x3
    add   x4, x4, x26
    br    x4

so a plain linear disassembler stops at the first `br`.  This tracer executes
the instruction subset used by these stubs (integer ops + stack slots +
literal loads) and records every `bl`/`blr` (ObjC msgSend / native call) with
its arguments, which recovers the real call sequence and string constants.

Unknown values (results of external calls) become symbolic terms so we can
still follow the control flow.

Usage:
  python tools/sg_emu.py 0x104916948 [maxsteps]
  python tools/sg_emu.py 0x104916948 --trace     # show every instruction
"""
import glob
import os
import re
import struct
import sys

from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM
from capstone.arm64 import ARM64_OP_REG, ARM64_OP_IMM, ARM64_OP_MEM

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPDIR = glob.glob(os.path.join(ROOT, 'analysis', 'tayo', 'Payload', '*.app'))[0]
BIN = os.path.join(APPDIR, os.path.splitext(os.path.basename(APPDIR))[0])

SEGS = [
    ('__TEXT', 0x100000000, 0x0c96c000, 0x0, 0x0c96c000),
    ('__DATA_CONST', 0x10c96c000, 0x05a0000, 0x0c96c000, 0x05a0000),
    ('__DATA', 0x10cf0c000, 0x1e94000, 0x0cf0c000, 0x0dec000),
    ('__LLVM_COV', 0x10eda0000, 0x54000, 0x0dcf8000, 0x4000),
    ('__LINKEDIT', 0x10edf4000, 0x89c0000, 0x0dcfc000, 0x89be420),
]
_f = open(BIN, 'rb')


def read_at(addr, n=256):
    for name, vm, vsize, off, fsize in SEGS:
        if vm <= addr < vm + vsize:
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
    return b''


def cstr(addr, maxlen=200):
    b = read_at(addr, maxlen)
    z = b.find(b'\0')
    if z >= 0:
        b = b[:z]
    try:
        s = b.decode('utf-8')
    except Exception:
        return None
    if s and all(32 <= ord(c) < 127 or c in '\n\t' for c in s):
        return s
    return None


SYM = {}
if os.path.exists(os.path.join(ROOT, 'analysis', 'out', 'symbols.tsv')):
    for line in open(os.path.join(ROOT, 'analysis', 'out', 'symbols.tsv'), encoding='utf-8'):
        p = line.rstrip('\n').split('\t')
        if len(p) < 4:
            continue
        try:
            SYM.setdefault(int(p[0], 16), p[3])
        except ValueError:
            pass

# GOT slot -> import name (tools/macho_binds.py)
try:
    import importlib.util as _ilu
    _spec = _ilu.spec_from_file_location('macho_binds', os.path.join(ROOT, 'tools', 'macho_binds.py'))
    _mb = _ilu.module_from_spec(_spec)
    _spec.loader.exec_module(_mb)
    BINDS = _mb.BINDS
except Exception:
    BINDS = {}

STUB_LO, STUB_HI = 0x10a620d58, 0x10a631120 + 0x1b1640


def stub_target(addr):
    """Decode adrp/ldr/br stub and return the imported symbol name."""
    code = read_at(addr, 12)
    if len(code) < 12:
        return None
    md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
    md.detail = True
    page = None
    for ins in md.disasm(code, addr):
        if ins.mnemonic == 'adrp':
            page = ins.operands[1].imm
        elif ins.mnemonic == 'ldr' and page is not None:
            disp = ins.operands[1].mem.disp
            return BINDS.get(page + disp)
        elif ins.mnemonic == 'br':
            break
    return None



class Sym(object):
    """Opaque value produced by an external call / unreadable memory."""
    __slots__ = ('expr',)

    def __init__(self, expr):
        self.expr = expr

    def __repr__(self):
        return '<%s>' % self.expr

    def __add__(self, o):
        return Sym('%s+%s' % (self.expr, o))

    __radd__ = __add__


def is_sym(v):
    return isinstance(v, Sym)


CFSTR_LO, CFSTR_HI = 0x10cd9e680, 0x10cef3ca0


def cfstring(addr):
    """Decode a __cfstring object: isa, flags, cstr ptr, length."""
    if not (CFSTR_LO <= addr < CFSTR_HI):
        return None
    p = struct.unpack('<Q', read_at(addr + 16, 8))[0] if len(read_at(addr + 16, 8)) == 8 else 0
    if 0x100000000 <= p < 0x120000000:
        return cstr(p, 300)
    return None


def fmt(v):
    if is_sym(v):
        return v.expr
    if isinstance(v, int):
        s = cfstring(v)
        if s:
            return '%#x(CF"%s")' % (v, s.replace('\n', '\\n'))
        s = cstr(v, 80)
        if s and len(s) >= 3:
            return '%#x("%s")' % (v, s.replace('\n', '\\n'))
        return '%#x' % (v & 0xffffffffffffffff)
    return str(v)


class Emu(object):
    def __init__(self, trace=False):
        self.r = {i: 0 for i in range(31)}
        self.sp = 0x7ff0000000
        self.mem = {}
        self.trace = trace
        self.calls = []
        self.branches = []
        self.flags = None
        self.pc = 0
        self.steps = 0
        self.md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
        self.md.detail = True

    # ---- memory ----
    def rd(self, addr, n=8):
        if is_sym(addr):
            return Sym('mem[%s]' % addr.expr)
        if addr in self.mem:
            return self.mem[addr]
        b = read_at(addr, n)
        if len(b) < n:
            return 0
        return int.from_bytes(b, 'little')

    def wr(self, addr, val, n=8):
        if is_sym(addr):
            return
        if is_sym(val):
            self.mem[addr] = val
            return
        self.mem[addr] = val & ((1 << (8 * n)) - 1)

    # ---- operand helpers ----
    def reg_class(self, regid):
        """Return (kind, index) with kind in {'x','w','sp','zr'}."""
        if regid == 5:          # SP
            return ('sp', 0)
        if regid in (8, 9):     # WZR / XZR
            return ('zr', 0)
        if regid == 2:          # FP == X29
            return ('x', 29)
        if regid == 3:          # LR == X30
            return ('x', 30)
        if 187 <= regid <= 217:  # W0..W30
            return ('w', regid - 187)
        if 218 <= regid <= 246:  # X0..X28
            return ('x', regid - 218)
        return ('x', None)

    def opv(self, op):
        if op.type == ARM64_OP_REG:
            v = self.opv_reg(op.reg)
            sh = getattr(op, 'shift', None)
            if sh is not None and getattr(sh, 'value', 0) and not is_sym(v):
                t = getattr(sh, 'type', 0)
                n = sh.value
                if t == 1:
                    v = (v << n) & 0xffffffffffffffff
                elif t == 3:
                    v >>= n
                elif t == 4:
                    v = (v >> n) if v < (1 << 63) else ((v - (1 << 64)) >> n) & 0xffffffffffffffff
                elif t == 5:
                    v = ((v >> n) | (v << (64 - n))) & 0xffffffffffffffff
            return v
        if op.type == ARM64_OP_IMM:
            v = op.imm & 0xffffffffffffffff
            sh = getattr(op, 'shift', None)
            if sh is not None and getattr(sh, 'value', 0):
                t = getattr(sh, 'type', 0)
                n = sh.value
                if t == 1:      # LSL
                    v = (v << n) & 0xffffffffffffffff
                elif t == 3:    # LSR
                    v >>= n
                elif t == 4:    # ASR
                    v = (v >> n) if v < (1 << 63) else ((v - (1 << 64)) >> n) & 0xffffffffffffffff
                elif t == 5:    # ROR
                    v = ((v >> n) | (v << (64 - n))) & 0xffffffffffffffff
            return v
        if op.type == ARM64_OP_MEM:
            base = self.opv_reg(op.mem.base)
            idx = self.opv_reg(op.mem.index)
            v = base
            if op.mem.disp:
                v = v + op.mem.disp if not is_sym(v) else Sym('%s+%#x' % (v.expr, op.mem.disp))
            if idx:
                v = v + idx if not is_sym(v) else Sym('%s+%s' % (v.expr, fmt(idx)))
            return v
        return 0

    def opv_reg(self, regid):
        kind, n = self.reg_class(regid)
        if kind == 'sp':
            return self.sp
        if kind == 'zr':
            return 0
        if n is None:
            return 0
        v = self.r.get(n, 0)
        if kind == 'w' and not is_sym(v):
            v &= 0xffffffff
        return v

    def setreg(self, regid, val):
        kind, n = self.reg_class(regid)
        if kind == 'sp':
            self.sp = val
            return
        if kind == 'zr' or n is None:
            return
        if kind == 'w' and not is_sym(val):
            val &= 0xffffffff
        self.r[n] = val

    def reg_width(self, regid):
        kind, _ = self.reg_class(regid)
        return 4 if kind == 'w' else 8

    # ---- condition flags ----
    def _nz(self, r, w):
        mask = (1 << (8 * w)) - 1
        r &= mask
        n = 1 if (r >> (8 * w - 1)) & 1 else 0
        z = 1 if r == 0 else 0
        return (n, z, 0, 0)

    def _sub_flags(self, a, b, w):
        mask = (1 << (8 * w)) - 1
        sa = a & mask
        sb = b & mask
        r = (sa - sb) & mask
        n, z, _, _ = self._nz(r, w)
        c = 1 if sa >= sb else 0
        sbit = 1 << (8 * w - 1)
        v = 1 if (((sa ^ sb) & (sa ^ r) & sbit) != 0) else 0
        return (n, z, c, v)

    def _add_flags(self, a, b, w):
        mask = (1 << (8 * w)) - 1
        sa = a & mask
        sb = b & mask
        full = sa + sb
        r = full & mask
        n, z, _, _ = self._nz(r, w)
        c = 1 if full > mask else 0
        sbit = 1 << (8 * w - 1)
        v = 1 if ((~(sa ^ sb) & (sa ^ r) & sbit) != 0) else 0
        return (n, z, c, v)

    def cond_holds(self, cond):
        if self.flags is None:
            return None
        n, z, c, v = self.flags
        c = c or 0
        v = v or 0
        return {
            'eq': z == 1, 'ne': z == 0,
            'cs': c == 1, 'hs': c == 1, 'cc': c == 0, 'lo': c == 0,
            'mi': n == 1, 'pl': n == 0,
            'vs': v == 1, 'vc': v == 0,
            'hi': (c == 1 and z == 0), 'ls': not (c == 1 and z == 0),
            'ge': n == v, 'lt': n != v,
            'gt': (z == 0 and n == v), 'le': not (z == 0 and n == v),
        }.get(cond)

    def do(self, ins):
        m = ins.mnemonic
        ops = ins.operands
        self.steps += 1

        if m == 'mov':
            self.setreg(ops[0].reg, self.opv(ops[1]))
        elif m in ('movz', 'movn'):
            v = ops[1].imm & 0xffff
            sh = getattr(ops[1], 'shift', None)
            shv = getattr(sh, 'value', 0) if sh is not None else 0
            v = v << shv
            if m == 'movn':
                v = (~v) & 0xffffffffffffffff
            self.setreg(ops[0].reg, v)
        elif m == 'movk':
            v = self.opv_reg(ops[0].reg)
            imm = ops[1].imm & 0xffff
            sh = getattr(ops[1], 'shift', None)
            shv = getattr(sh, 'value', 0) if sh is not None else 0
            if is_sym(v):
                self.setreg(ops[0].reg, v)
            else:
                v = (v & ~(0xffff << shv)) | (imm << shv)
                self.setreg(ops[0].reg, v)
        elif m in ('add', 'adds', 'sub', 'subs'):
            a = self.opv(ops[1])
            b = self.opv(ops[2])
            if is_sym(a) or is_sym(b):
                self.setreg(ops[0].reg, Sym('%s%c%s' % (fmt(a), '+' if m.startswith('add') else '-', fmt(b))))
                if m.endswith('s'):
                    self.flags = None
            else:
                w = self.reg_width(ops[0].reg)
                if m.endswith('s'):
                    self.flags = self._add_flags(a, b, w) if m.startswith('add') else self._sub_flags(a, b, w)
                self.setreg(ops[0].reg, (a + b if m.startswith('add') else a - b) & 0xffffffffffffffff)
        elif m in ('mvn',):
            a = self.opv(ops[1])
            if is_sym(a):
                self.setreg(ops[0].reg, Sym('~%s' % fmt(a)))
            else:
                self.setreg(ops[0].reg, (~a) & 0xffffffffffffffff)
        elif m in ('neg', 'negs'):
            a = self.opv(ops[1])
            if is_sym(a):
                self.setreg(ops[0].reg, Sym('-%s' % fmt(a)))
            else:
                self.setreg(ops[0].reg, (-a) & 0xffffffffffffffff)
        elif m in ('eor', 'orr', 'and', 'bic', 'orn', 'eon'):
            a = self.opv(ops[1])
            b = self.opv(ops[2])
            if is_sym(a) or is_sym(b):
                self.setreg(ops[0].reg, Sym('%s(%s,%s)' % (m, fmt(a), fmt(b))))
            else:
                if m == 'eor':
                    v = a ^ b
                elif m == 'orr':
                    v = a | b
                elif m == 'and':
                    v = a & b
                elif m == 'bic':
                    v = a & ~b
                elif m == 'orn':
                    v = a | ~b
                else:
                    v = ~(a ^ b)
                self.setreg(ops[0].reg, v & 0xffffffffffffffff)
        elif m in ('lsl', 'lsr', 'asr'):
            a = self.opv(ops[1])
            b = self.opv(ops[2]) & 63
            if is_sym(a):
                self.setreg(ops[0].reg, Sym('%s(%s,%d)' % (m, a.expr, b)))
            else:
                if m == 'lsl':
                    v = a << b
                elif m == 'lsr':
                    v = a >> b
                else:
                    v = a >> b if a < (1 << 63) else (a - (1 << 64)) >> b
                self.setreg(ops[0].reg, v & 0xffffffffffffffff)
        elif m in ('ubfx',):
            a = self.opv(ops[1])
            lsb = self.opv(ops[2])
            width = self.opv(ops[3])
            if not is_sym(a):
                self.setreg(ops[0].reg, (a >> lsb) & ((1 << width) - 1))
        elif m in ('ubfiz',):
            a = self.opv(ops[1])
            lsb = self.opv(ops[2])
            width = self.opv(ops[3])
            if not is_sym(a):
                self.setreg(ops[0].reg, (a & ((1 << width) - 1)) << lsb)
        elif m in ('sxtw', 'uxtw', 'sxth', 'uxth', 'sxtb', 'uxtb'):
            a = self.opv(ops[1])
            if not is_sym(a):
                bits = {'sxtw': 32, 'uxtw': 32, 'sxth': 16, 'uxth': 16, 'sxtb': 8, 'uxtb': 8}[m]
                v = a & ((1 << bits) - 1)
                if m.startswith('s') and v >> (bits - 1):
                    v -= (1 << bits)
                self.setreg(ops[0].reg, v & 0xffffffffffffffff)
            else:
                self.setreg(ops[0].reg, a)
        elif m in ('mul', 'madd', 'msub'):
            a = self.opv(ops[1])
            b = self.opv(ops[2])
            c = self.opv(ops[3]) if len(ops) > 3 else 0
            if is_sym(a) or is_sym(b) or is_sym(c):
                self.setreg(ops[0].reg, Sym('mul(%s,%s)+%s' % (fmt(a), fmt(b), fmt(c))))
            else:
                v = (a * b + c) if m == 'madd' else ((a * b - c) if m == 'mul' else (c - a * b))
                self.setreg(ops[0].reg, v & 0xffffffffffffffff)
        elif m in ('umull', 'smull', 'umaddl', 'smaddl', 'umsubl'):
            a = self.opv(ops[1])
            b = self.opv(ops[2])
            c = self.opv(ops[3]) if len(ops) > 3 else 0
            if is_sym(a) or is_sym(b):
                self.setreg(ops[0].reg, Sym('mul(%s,%s)' % (fmt(a), fmt(b))))
            else:
                wa = a & 0xffffffff
                wb = b & 0xffffffff
                if m.startswith('s'):
                    if wa >> 31:
                        wa -= 1 << 32
                    if wb >> 31:
                        wb -= 1 << 32
                v = wa * wb
                if m.endswith('l'):
                    v += c
                self.setreg(ops[0].reg, v & 0xffffffffffffffff)
        elif m == 'adr':
            self.setreg(ops[0].reg, self.opv(ops[1]))
        elif m == 'adrp':
            self.setreg(ops[0].reg, self.opv(ops[1]))
        elif m in ('ldr', 'ldrb', 'ldrh', 'ldrsw', 'ldrsb', 'ldur', 'ldurb'):
            addr = self.opv(ops[1])
            w = self.reg_width(ops[0].reg)
            if m == 'ldrsw':
                v = self.rd(addr, 4)
                if not is_sym(v):
                    v &= 0xffffffff
                    if v >> 31:
                        v -= 1 << 32
                    v &= 0xffffffffffffffff
            elif m in ('ldrb', 'ldurb'):
                v = self.rd(addr, 1) & 0xff
            elif m == 'ldrh':
                v = self.rd(addr, 2) & 0xffff
            elif m in ('ldrsb',):
                v = self.rd(addr, 1) & 0xff
                if v >> 7:
                    v -= 1 << 8
                v &= 0xffffffffffffffff
            else:
                v = self.rd(addr, w)
                if not is_sym(v):
                    v &= (1 << (8 * w)) - 1
            self.setreg(ops[0].reg, v)
        elif m in ('str', 'strb', 'strh', 'stur', 'sturb'):
            addr = self.opv(ops[1])
            v = self.opv(ops[0])
            n = 1 if m in ('strb', 'sturb') else (2 if m == 'strh' else self.reg_width(ops[0].reg))
            self.wr(addr, v, n)
        elif m in ('stp', 'ldp', 'stnp', 'ldnp'):
            a0 = self.opv(ops[0])
            a1 = self.opv(ops[1])
            addr = self.opv(ops[2])
            w = self.reg_width(ops[0].reg)
            if m.startswith('st'):
                self.wr(addr, a0, w)
                self.wr(addr + w, a1, w)
            else:
                self.setreg(ops[0].reg, self.rd(addr, w))
                self.setreg(ops[1].reg, self.rd(addr + w, w))
        elif m in ('cmp', 'cmn', 'tst'):
            a = self.opv(ops[0])
            b = self.opv(ops[1]) if len(ops) > 1 else 0
            w = self.reg_width(ops[0].reg) if ops[0].type == ARM64_OP_REG else 8
            if not (is_sym(a) or is_sym(b)):
                if m == 'cmp':
                    self.flags = self._sub_flags(a, b, w)
                elif m == 'cmn':
                    self.flags = self._add_flags(a, b, w)
                else:
                    r = a & b
                    self.flags = self._nz(r, w)
            else:
                self.flags = None
        elif m in ('csel', 'csinc', 'csinv', 'csneg'):
            cond = ins.op_str.split(',')[-1].strip()
            h = self.cond_holds(cond)
            if h is None:
                self.setreg(ops[0].reg, self.opv(ops[1]))
            else:
                v = self.opv(ops[1]) if h else self.opv(ops[2])
                if m == 'csinc' and not h:
                    v = v + 1 if not is_sym(v) else Sym('%s+1' % fmt(v))
                if m == 'csinv' and not h:
                    v = (~v) & 0xffffffffffffffff if not is_sym(v) else Sym('~%s' % fmt(v))
                if m == 'csneg' and not h:
                    v = (-v) & 0xffffffffffffffff if not is_sym(v) else Sym('-%s' % fmt(v))
                self.setreg(ops[0].reg, v)
        elif m in ('cset', 'csetm'):
            self.setreg(ops[0].reg, 1)
        elif m in ('ccmp', 'ccmn'):
            pass
        elif m == 'br':
            return ('jmp', self.opv(ops[0]))
        elif m.startswith('b.') and m[2:] in ('eq', 'ne', 'lt', 'gt', 'le', 'ge', 'hi', 'ls', 'cs', 'hs', 'cc', 'lo', 'mi', 'pl', 'vs', 'vc'):
            tgt = self.opv(ops[0])
            if is_sym(tgt):
                return ('stop', 'symbolic branch %s' % tgt.expr)
            cond = m[2:]
            h = self.cond_holds(cond)
            if h is None:
                self.branches.append((self.pc, tgt))
                return None
            return ('jmp', tgt) if h else None
        elif m == 'b':
            tgt = self.opv(ops[0])
            if is_sym(tgt):
                return ('stop', 'symbolic branch %s' % tgt.expr)
            return ('jmp', tgt)
        elif m in ('cbz', 'cbnz'):
            v = self.opv(ops[0])
            tgt = self.opv(ops[1])
            if is_sym(v):
                # assume the object/pointer is non-nil (normal path)
                self.branches.append((self.pc, tgt))
                return ('jmp', tgt) if m == 'cbnz' else None
            taken = (v == 0) if m == 'cbz' else (v != 0)
            return ('jmp', tgt) if taken else None
        elif m in ('tbz', 'tbnz'):
            v = self.opv(ops[0])
            bit = self.opv(ops[1])
            tgt = self.opv(ops[2])
            if is_sym(v):
                self.branches.append((self.pc, tgt))
                return None
            taken = ((v >> bit) & 1) == 0 if m == 'tbz' else ((v >> bit) & 1) == 1
            return ('jmp', tgt) if taken else None
        elif m == 'bl':
            tgt = self.opv(ops[0])
            self.call(tgt)
        elif m == 'blr':
            tgt = self.opv(ops[0])
            self.call(tgt)
        elif m == 'ret':
            return ('ret', self.r[0])
        elif m in ('nop', 'dmb', 'dsb', 'isb', 'prfm', 'hint'):
            pass
        else:
            # unknown op: mark destination as symbolic to keep going
            if ops and ops[0].type == ARM64_OP_REG:
                self.setreg(ops[0].reg, Sym('unk_%s' % m))
        return None

    def call(self, tgt):
        name = None
        if not is_sym(tgt):
            name = SYM.get(tgt)
            if name is None and STUB_LO <= tgt < STUB_HI:
                name = stub_target(tgt)
            if name is None:
                name = 'sub_%x' % tgt
        else:
            name = tgt.expr

        if name in ('_objc_msgSend', '_objc_msgSendSuper2'):
            selptr = self.r.get(1, 0)
            sel = None
            if not is_sym(selptr):
                sel = cstr(selptr, 160)
            sel = sel or '?'
            args = [self.r.get(i, 0) for i in range(2, 8)]
            self.calls.append(('msg', sel, self.r.get(0, 0), args, self.steps))
            self.r[0] = Sym('ret[%s]' % sel)
        elif name.startswith('_objc_msgSend$'):
            selname = name[len('_objc_msgSend$'):].replace('.island', '')
            self.calls.append(('msg', selname, self.r.get(0, 0),
                               [self.r.get(i, 0) for i in range(1, 8)], self.steps))
            self.r[0] = Sym('ret[%s]' % selname)
        elif name in ('_objc_retain', '_objc_retainAutoreleasedReturnValue',
                      '_objc_retainAutorelease', '_objc_retainAutoreleaseReturnValue',
                      '_objc_autoreleaseReturnValue'):
            self.calls.append(('call', name, self.r.get(0, 0),
                               [self.r.get(i, 0) for i in range(1, 8)], self.steps))
            self.r[0] = self.r.get(0, 0)
        elif name in ('_objc_release', '_objc_storeStrong', '_objc_autorelease',
                      '_objc_destroyWeak'):
            self.calls.append(('call', name, self.r.get(0, 0),
                               [self.r.get(i, 0) for i in range(1, 8)], self.steps))
        else:
            args = [self.r.get(i, 0) for i in range(8)]
            self.calls.append(('call', name, args[0], args[1:], self.steps))
            self.r[0] = Sym('ret[%s]' % name)

    def run(self, start, maxsteps=200000):
        pc = start
        seen = {}
        while self.steps < maxsteps:
            code = read_at(pc, 4)
            if len(code) < 4:
                return 'oob at %#x' % pc
            ins = next(self.md.disasm(code, pc), None)
            if ins is None:
                return 'bad insn at %#x' % pc
            self.pc = pc
            if self.trace:
                print('%#x  %-8s %s' % (pc, ins.mnemonic, ins.op_str))
            r = self.do(ins)
            if r:
                if r[0] == 'ret':
                    return ('ret', r[1])
                if r[0] == 'stop':
                    return r[1]
                if r[0] == 'jmp':
                    pc = r[1]
                    if is_sym(pc):
                        return 'symbolic pc'
                    continue
            pc += 4
            if seen.get(pc, 0) > 64:
                return 'loop at %#x' % pc
            seen[pc] = seen.get(pc, 0) + 1
        return 'maxsteps'


def main():
    start = int(sys.argv[1], 16)
    trace = '--trace' in sys.argv
    maxs = 200000
    for a in sys.argv[2:]:
        if a.isdigit():
            maxs = int(a)
    e = Emu(trace=trace)
    for i in range(8):
        e.r[i] = Sym('arg%d' % i)
    # optional concrete register values: --reg x0=0x29cd,x1=0x1234
    for a in sys.argv[2:]:
        if '=' not in a:
            continue
        k, v = a.split('=', 1)
        k = k.strip().lower().lstrip('xw')
        if not k.isdigit():
            continue
        e.r[int(k)] = int(v, 0)
    res = e.run(start, maxs)
    print('=== result:', res)
    print('=== %d steps, %d calls' % (e.steps, len(e.calls)))
    if e.branches:
        print('=== conditional branches with unknown condition:')
        for at, tgt in e.branches[:20]:
            print('    %#x -> %#x %s' % (at, tgt, SYM.get(tgt, '')))
    for kind, name, self_, args, step in e.calls:
        if kind == 'call' and name in ('_objc_retain', '_objc_release', '_objc_storeStrong',
                                       '_objc_autorelease', '_objc_retainAutoreleasedReturnValue',
                                       '_objc_retainAutorelease', '_objc_retainAutoreleaseReturnValue',
                                       '_objc_autoreleaseReturnValue', '_objc_destroyWeak'):
            continue
        print('[%6d] %s %s' % (step, 'MSG ' if kind == 'msg' else 'CALL',
                               name))
        if kind == 'msg':
            print('        recv=%s' % fmt(self_))
            for i, a in enumerate(args):
                if a:
                    print('        a%d  =%s' % (i, fmt(a)))
        else:
            print('        x0  =%s' % fmt(self_))
            for i, a in enumerate(args):
                if a:
                    print('        x%d  =%s' % (i + 1, fmt(a)))


if __name__ == '__main__':
    main()
