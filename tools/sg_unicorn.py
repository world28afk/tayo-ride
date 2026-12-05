#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Unicorn harness for SecurityGuard SGMain (com.tayo.msbox 1.67).

Goal: run `-[SecurityGuardOpenInitialize privateInitialize:]` far enough to
populate the SG global state, then call the sign core with requestType=4 and
read the 32-hex `sign`.

This is a *real* ARM64 emulation (not the symbolic tracer in sg_emu.py).  It
maps the Mach-O segments, redirects every imported symbol to a Python stub,
and implements a tiny ObjC/Foundation object model for the handful of
selectors used during initialization.
"""
import os
import struct
import sys
import unicorn
from unicorn import (
    Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_INTR, UC_HOOK_MEM_UNMAPPED,
    UC_HOOK_CODE, UC_HOOK_MEM_WRITE, UC_PROT_ALL, UC_PROT_READ, UC_PROT_WRITE, UC_PROT_EXEC,
)
from unicorn.arm64_const import (
    UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_X2, UC_ARM64_REG_X3,
    UC_ARM64_REG_X4, UC_ARM64_REG_X5, UC_ARM64_REG_X6, UC_ARM64_REG_X7,
    UC_ARM64_REG_X8, UC_ARM64_REG_SP, UC_ARM64_REG_LR, UC_ARM64_REG_PC,
)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import macho_binds as MB

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPDIR = MB.APPDIR
BIN = MB.BIN
DATA = open(BIN, 'rb').read()

PAGE = 0x1000
STACK_BASE = 0x700000000
STACK_SIZE = 0x200000
HEAP_BASE = 0x500000000
HEAP_SIZE = 0x4000000
STUB_BASE = 0x300000000
RET_MAGIC = 0x7F0000000

# ---------------------------------------------------------------------------
# memory
# ---------------------------------------------------------------------------

def align(v, a=PAGE):
    return (v + a - 1) & ~(a - 1)


class Emu:
    def __init__(self):
        self.uc = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
        self.heap = HEAP_BASE
        self.heap_end = HEAP_BASE + HEAP_SIZE
        self.objs = {}
        self.next_obj = 0x400000000
        self.files = {}
        self.stub_of = {}
        self.name_of_stub = {}
        self.msg_count = 0
        self.call_count = 0
        self.trace = os.environ.get('SG_TRACE') == '1'
        self.native_imps = {'getInitConfig:withAppPath:': 0x10491d024}
        self.tmpdir = os.path.join(os.environ.get('TEMP', '/tmp'), 'tayo_sg')
        try:
            os.makedirs(self.tmpdir, exist_ok=True)
        except Exception:
            pass
        self._map_segments()
        self._map_regions()
        self._bind_imports()
        self._hooks()

    def _map_segments(self):
        for name, vm, vsize, off, fsize, sects in MB.SEGS:
            size = align(vsize)
            try:
                self.uc.mem_map(vm, size, UC_PROT_ALL)
            except Exception:
                # overlapping / already mapped
                pass
            n = min(fsize, len(DATA) - off)
            if n > 0:
                self.uc.mem_write(vm, DATA[off:off + n])
            # zero the bss part
            if size > n:
                self.uc.mem_write(vm + n, bytes(size - n))

    def _map_regions(self):
        self.uc.mem_map(STACK_BASE, STACK_SIZE, UC_PROT_ALL)
        self.uc.mem_map(HEAP_BASE, HEAP_SIZE, UC_PROT_ALL)
        self.uc.mem_map(0x400000000, 0x100000, UC_PROT_ALL)
        self.uc.mem_map(RET_MAGIC, PAGE, UC_PROT_ALL)
        self.uc.mem_write(RET_MAGIC, b'\x00\x00\x20\xd4')  # brk #1

    def _bind_imports(self):
        binds = dict(MB.BINDS)
        try:
            import macho_binds_all
            extra = macho_binds_all.build()
            for slot, name in extra.items():
                binds.setdefault(slot, name)
        except Exception as e:
            print('!! full binds unavailable:', e)
        self.binds = binds
        for slot, name in sorted(binds.items()):
            if name not in self.stub_of:
                idx = len(self.stub_of)
                stub = STUB_BASE + idx * PAGE
                try:
                    self.uc.mem_map(stub, PAGE, UC_PROT_ALL)
                except Exception:
                    pass
                self.uc.mem_write(stub, b'\x00\x00\x20\xd4')  # brk #0
                self.stub_of[name] = stub
                self.name_of_stub[stub] = name
            try:
                self.uc.mem_write(slot, struct.pack('<Q', self.stub_of[name]))
            except Exception:
                pass

    def _hooks(self):
        self.uc.hook_add(UC_HOOK_INTR, self._on_intr)
        self.uc.hook_add(UC_HOOK_MEM_UNMAPPED, self._on_unmapped)
        if os.environ.get('SG_CALLS') == '1':
            self.uc.hook_add(UC_HOOK_CODE, self._on_calls)
        watch = os.environ.get('SG_WATCH')
        if watch:
            self.watch = {int(x, 16) for x in watch.split(',') if x}
            self.uc.hook_add(UC_HOOK_CODE, self._on_watch)
        mw = os.environ.get('SG_MEMWATCH')
        if mw:
            self.memwatch = {int(x, 16) for x in mw.split(',') if x}
            self.uc.hook_add(UC_HOOK_MEM_WRITE, self._on_memwrite)
        if self.trace:
            self.uc.hook_add(UC_HOOK_CODE, self._on_code)

    def _on_calls(self, uc, address, size, user):
        if self.call_count > 20000:
            return
        try:
            ins = struct.unpack('<I', uc.mem_read(address, 4))[0]
        except Exception:
            return
        # BL imm26 (opcode 100101) or B imm26 (000101)
        if (ins & 0xFC000000) == 0x94000000 or (ins & 0xFC000000) == 0x14000000:
            imm = ins & 0x03FFFFFF
            if imm & 0x02000000:
                imm -= 0x04000000
            tgt = (address + (imm << 2)) & 0xFFFFFFFFFFFFFFFF
            self.call_count += 1
            sp = uc.reg_read(UC_ARM64_REG_SP)
            kind = 'BL' if (ins & 0xFC000000) == 0x94000000 else 'B '
            print('  %s %#x -> %#x  sp=%#x' % (kind, address, tgt, sp))
        elif (ins & 0xFFFFFC1F) == 0xD63F0000:  # blr Xn
            rn = (ins >> 5) & 0x1F
            tgt = uc.reg_read(getattr(__import__('unicorn.arm64_const', fromlist=['x']), 'UC_ARM64_REG_X%d' % rn))
            self.call_count += 1
            sp = uc.reg_read(UC_ARM64_REG_SP)
            print('  BLR %#x -> %#x  sp=%#x' % (address, tgt, sp))

    # -- hooks -------------------------------------------------------------

    def _on_memwrite(self, uc, access, address, size, value, user):
        for a in self.memwatch:
            if a <= address < a + 8:
                print('MEMW %#x size=%d val=%#x pc=%#x' % (
                    address, size, value, uc.reg_read(UC_ARM64_REG_PC)))

    def _on_watch(self, uc, address, size, user):
        if address in self.watch:
            regs = [uc.reg_read(r) for r in (
                UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_X2, UC_ARM64_REG_X3,
                UC_ARM64_REG_X4, UC_ARM64_REG_X5, UC_ARM64_REG_X6, UC_ARM64_REG_X7)]
            sp = uc.reg_read(UC_ARM64_REG_SP)
            lr = uc.reg_read(UC_ARM64_REG_LR)
            stk = struct.unpack('<8Q', uc.mem_read(sp, 64))
            print('WATCH %#x  lr=%#x  sp=%#x' % (address, lr, sp))
            print('   x0..x7 =', ' '.join('%#x' % r for r in regs))
            hi = [uc.reg_read(getattr(__import__('unicorn.arm64_const', fromlist=['x']), 'UC_ARM64_REG_X%d' % i)) for i in range(8, 29)]
            print('   x8..x28=', ' '.join('%#x' % r for r in hi))
            print('   stack  =', ' '.join('%#x' % r for r in stk))
            for i in (0, 1, 2, 3):
                a = regs[i]
                if 0x100000000 <= a < 0x800000000:
                    try:
                        print('   [x%d] %#x:' % (i, a), bytes(uc.mem_read(a, 32)).hex())
                    except Exception:
                        pass
            if os.environ.get('SG_FOLLOW') == '1':
                try:
                    words = struct.unpack('<8Q', uc.mem_read(regs[0], 64))
                    for w in words[1:6]:
                        if 0x100000000 <= w < 0x800000000:
                            try:
                                b = bytes(uc.mem_read(w, 32))
                                print('   -> %#x: %s  %r' % (w, b.hex(), b[:16]))
                            except Exception:
                                pass
                except Exception:
                    pass

    def _on_code(self, uc, address, size, user):
        if self.msg_count < 4000:
            print('  %#x' % address)

    def _on_unmapped(self, uc, access, address, size, value, user):
        # grow the heap on demand
        if HEAP_BASE <= address < HEAP_BASE + HEAP_SIZE * 4:
            base = address & ~(PAGE - 1)
            try:
                uc.mem_map(base, PAGE, UC_PROT_ALL)
                return True
            except Exception:
                return False
        return False

    def _on_intr(self, uc, intno, user):
        pc = uc.reg_read(UC_ARM64_REG_PC)
        if pc == RET_MAGIC:
            uc.emu_stop()
            return
        name = self.name_of_stub.get(pc)
        if name is None:
            print('!! unknown brk at %#x' % pc)
            uc.emu_stop()
            return
        lr = uc.reg_read(UC_ARM64_REG_LR)
        args = [uc.reg_read(r) for r in (
            UC_ARM64_REG_X0, UC_ARM64_REG_X1, UC_ARM64_REG_X2, UC_ARM64_REG_X3,
            UC_ARM64_REG_X4, UC_ARM64_REG_X5, UC_ARM64_REG_X6, UC_ARM64_REG_X7)]
        # Some selectors are better served by running the real ObjC IMP than by
        # the Python approximations below (notably getInitConfig:, which drives
        # the LVM/datastore configuration). Redirect objc_msgSend to the IMP.
        if name in ('_objc_msgSend', '_objc_msgSendSuper2'):
            try:
                selname = self.cstr(args[1])
            except Exception:
                selname = ''
            imp = getattr(self, 'native_imps', {}).get(selname)
            if imp:
                uc.reg_write(UC_ARM64_REG_PC, imp)
                return
        ret = self.dispatch(name, args)
        uc.reg_write(UC_ARM64_REG_X0, ret & 0xFFFFFFFFFFFFFFFF)
        uc.reg_write(UC_ARM64_REG_PC, lr)

    # -- helpers -----------------------------------------------------------

    def read(self, addr, n):
        return self.uc.mem_read(addr, n)

    def write(self, addr, data):
        self.uc.mem_write(addr, data)

    def cstr(self, addr, maxlen=512):
        if addr == 0:
            return ''
        out = bytearray()
        for i in range(maxlen):
            try:
                b = self.uc.mem_read(addr + i, 1)[0]
            except Exception:
                if i == 0:
                    return '<bad:%#x>' % addr
                break
            if b == 0:
                break
            out.append(b)
        return out.decode('utf-8', 'replace')

    def alloc(self, data):
        addr = self.heap
        self.heap = align(addr + len(data) + 16)
        self.uc.mem_write(addr, data)
        return addr

    def cstring(self, s):
        return self.alloc(s.encode('utf-8') + b'\0')

    def new_obj(self, type_id, payload=0):
        addr = self.next_obj
        self.next_obj += 0x40
        self.uc.mem_write(addr, struct.pack('<QQ', type_id, payload))
        return addr

    def obj(self, addr):
        if addr == 0:
            return (0, 0)
        try:
            t, p = struct.unpack('<QQ', self.uc.mem_read(addr, 16))
            return (t, p)
        except Exception:
            return (0, 0)

    def argstr(self, a):
        """Decode an ObjC string argument (object), a CFString, or a raw C string."""
        if a == 0:
            return ''
        t, p = self.obj(a)
        if t == 2:
            return self.cstr(p)
        # CFString constant: {isa=0, flags, data_ptr, length}
        try:
            isa, flags = struct.unpack('<QQ', self.uc.mem_read(a, 16))
            ptr, ln = struct.unpack('<QQ', self.uc.mem_read(a + 16, 16))
            if 0x100000000 <= ptr < 0x110000000 and 0 < ln < 4096:
                return self.cstr(ptr, maxlen=ln + 1)
        except Exception:
            pass
        return self.cstr(a)

    def new_string(self, s):
        return self.new_obj(2, self.cstring(s))

    def new_array(self, items):
        payload = struct.pack('<Q', len(items)) + b''.join(struct.pack('<Q', x) for x in items)
        ptr = self.alloc(payload)
        return self.new_obj(3, ptr)

    def new_dict(self, items):
        # items: list of (key_string_obj, value_obj)
        payload = struct.pack('<Q', len(items)) + b''.join(struct.pack('<QQ', k, v) for k, v in items)
        ptr = self.alloc(payload)
        return self.new_obj(4, ptr)

    def new_number(self, n):
        return self.new_obj(5, n & 0xFFFFFFFFFFFFFFFF)

    def new_data(self, b):
        ptr = self.alloc(b)
        return self.new_obj(6, ptr)

    def obj_count(self, addr):
        t, p = self.obj(addr)
        if t not in (3, 4):
            return 0
        return struct.unpack('<Q', self.uc.mem_read(p, 8))[0]

    # -- dispatch ----------------------------------------------------------

    def dispatch(self, name, args):
        if name in ('_objc_retainAutoreleasedReturnValue', '_objc_retain',
                    '_objc_autoreleaseReturnValue', '_objc_retainAutorelease',
                    '_objc_autorelease', '_objc_opt_self', '_objc_opt_class'):
            return args[0]
        if name == '_objc_storeStrong':
            if args[0]:
                self.write(args[0], struct.pack('<Q', args[1]))
            return 0
        if name in ('_objc_release', '_objc_sync_enter', '_objc_sync_exit'):
            return 0
        if name in ('_objc_msgSend', '_objc_msgSendSuper2'):
            return self.msg_send(args[0], args[1], args[2:])
        if name == '_malloc':
            return self.alloc(bytes(args[0] or 1))
        if name == '_calloc':
            n = (args[0] or 1) * (args[1] or 1)
            addr = self.alloc(bytes(n))
            return addr
        if name == '_free':
            return 0
        if name in ('_memcpy', '_memmove'):
            dst, src, n = args[0], args[1], args[2]
            self.uc.mem_write(dst, bytes(self.uc.mem_read(src, n)))
            return dst
        if name == '_memset':
            dst, val, n = args[0], args[1] & 0xFF, args[2]
            self.uc.mem_write(dst, bytes([val]) * n)
            return dst
        if name == '_bzero':
            dst, n = args[0], args[1]
            self.uc.mem_write(dst, bytes(n))
            return dst
        if name in ('_memset_pattern16', '_memset_pattern4', '_memset_pattern8'):
            dst, pat, n = args[0], args[1], args[2]
            unit = 16 if name.endswith('16') else (8 if name.endswith('8') else 4)
            p = bytes(self.uc.mem_read(pat, unit))
            buf = (p * ((n + unit - 1) // unit))[:n]
            self.uc.mem_write(dst, buf)
            return dst
        if name == '_memcmp':
            a = bytes(self.uc.mem_read(args[0], args[2]))
            b = bytes(self.uc.mem_read(args[1], args[2]))
            return 0 if a == b else (1 if a > b else -1)
        if name == '_strlen':
            return len(self.cstr(args[0], 1 << 20))
        if name in ('_strcmp', '_strncmp'):
            a = self.cstr(args[0])
            b = self.cstr(args[1])
            if os.environ.get('SG_LOG') == '1':
                try:
                    print('  strcmp(%#x=%r, %#x=%r)' % (args[0], a[:80], args[1], b[:80]))
                except Exception:
                    print('  strcmp(%#x, %#x)' % (args[0], args[1]))
            if name == '_strncmp':
                a, b = a[:args[2]], b[:args[2]]
            return 0 if a == b else (1 if a > b else -1)
        if name in ('_strcpy', '_strncpy'):
            s = self.cstr(args[1])
            if name == '_strncpy':
                s = s[:args[2]]
            self.write(args[0], s.encode() + b'\0')
            return args[0]
        if name in ('_printf', '_fprintf', '_NSLog', '_puts', '_fputs'):
            if os.environ.get('SG_LOG') == '1':
                print('  [log]', self.cstr(args[0])[:200])
            return 0
        if name == '_snprintf':
            fmt = self.cstr(args[1])
            out = fmt
            self.write(args[0], out.encode()[:max(0, args[2] - 1)] + b'\0')
            return len(out)
        if name == '_fopen':
            path = self.cstr(args[0])
            mode = self.cstr(args[1])
            if os.environ.get('SG_LOG') == '1':
                print('  fopen(%r, %r) lr=%#x' % (path, mode, self.uc.reg_read(UC_ARM64_REG_LR)))
            pymode = 'rb'
            if 'w' in mode:
                pymode = 'wb'
            elif 'a' in mode:
                pymode = 'ab'
            elif '+' in mode:
                pymode = 'r+b' if 'r' in mode else 'w+b'
            try:
                if 'w' in mode or 'a' in mode or '+' in mode:
                    os.makedirs(os.path.dirname(path) or '.', exist_ok=True)
                f = open(path, pymode)
            except Exception:
                return 0
            h = 0x600000000 + len(self.files) * 0x1000
            self.files[h] = f
            return h
        if name == '_NSTemporaryDirectory':
            return self.new_string(self.tmpdir)
        if name == '_confstr':
            name_id, buf, ln = args[0], args[1], args[2]
            val = (self.tmpdir + '\0').encode()
            if buf and ln:
                self.write(buf, val[:ln])
            return len(val)
        if name == '_getenv':
            key = self.cstr(args[0])
            if key in ('TMPDIR', 'TMP', 'TEMP'):
                return self.cstring(self.tmpdir)
            if key == 'HOME':
                return self.cstring(self.tmpdir)
            return 0
        if name == '_gettimeofday':
            import time as _t
            tv, tz = args[0], args[1]
            if tv:
                now = _t.time()
                self.write(tv, struct.pack('<QQ', int(now), int((now % 1) * 1e6)))
            return 0
        if name == '_getpid':
            return 4242
        if name == '_srand48':
            self.rng = int(args[0]) & 0xFFFFFFFF
            return 0
        if name == '_srand':
            self.rng = int(args[0]) & 0xFFFFFFFF
            return 0
        if name == '_rand':
            self.rng = getattr(self, 'rng', 1)
            self.rng = (self.rng * 1103515245 + 12345) & 0x7FFFFFFF
            return self.rng
        if name in ('_lrand48', '_random'):
            import random as _r
            self.rng = getattr(self, 'rng', 1)
            self.rng = (self.rng * 1103515245 + 12345) & 0x7FFFFFFF
            return self.rng
        if name == '_arc4random':
            import random as _r
            return _r.getrandbits(32)
        if name == '_arc4random_buf':
            import random as _r
            n = args[1]
            self.write(args[0], bytes(_r.getrandbits(8) for _ in range(n)))
            return 0
        if name == '_time':
            import time as _t
            now = int(_t.time())
            if args[0]:
                self.write(args[0], struct.pack('<Q', now))
            return now
        if name == '_fclose':
            f = self.files.pop(args[0], None)
            if f:
                f.close()
            return 0
        # --- POSIX file API used by SG to load key material / bytecode ---
        if name in ('_open', '_openat'):
            if name == '_open':
                path, flags = self.cstr(args[0]), args[1]
            else:
                path, flags = self.cstr(args[1]), args[2]
            if os.environ.get('SG_LOG') == '1':
                print('  open(%r, %#x)' % (path, flags))
            try:
                f = open(path, 'rb')
            except Exception:
                return -1
            fd = 100 + len(self.files)
            self.files[fd] = f
            return fd
        if name == '_read':
            fd, buf, n = args[0], args[1], args[2]
            f = self.files.get(fd)
            if not f:
                return -1
            data = f.read(n)
            if data:
                self.write(buf, data)
            return len(data)
        if name == '_pread':
            fd, buf, n, off = args[0], args[1], args[2], args[3]
            f = self.files.get(fd)
            if not f:
                return -1
            cur = f.tell()
            f.seek(off)
            data = f.read(n)
            f.seek(cur)
            if data:
                self.write(buf, data)
            return len(data)
        if name == '_close':
            f = self.files.pop(args[0], None)
            if f:
                f.close()
            return 0
        if name == '_lseek':
            f = self.files.get(args[0])
            if not f:
                return -1
            whence = args[2]
            if whence == 0:
                f.seek(args[1])
            elif whence == 1:
                f.seek(args[1], 1)
            else:
                f.seek(args[1], 2)
            return f.tell()
        if name in ('_fstat', '_fstat64', '_stat', '_stat64'):
            if name.startswith('_fstat'):
                fd, st = args[0], args[1]
                f = self.files.get(fd)
            else:
                path = self.cstr(args[0])
                st = args[1]
                try:
                    f = open(path, 'rb')
                except Exception:
                    f = None
            size = 0
            if f:
                cur = f.tell()
                f.seek(0, 2)
                size = f.tell()
                f.seek(cur)
            self.write(st, bytes(0x90))
            self.write(st + 0x60, struct.pack('<Q', size))  # st_size
            return 0
        if name == '_mmap':
            addr, length, prot, flags, fd, off = args[:6]
            f = self.files.get(fd)
            if f is None:
                return 0xFFFFFFFFFFFFFFFF  # MAP_FAILED
            cur = f.tell()
            f.seek(off)
            data = f.read(length)
            f.seek(cur)
            p = self.alloc(bytes(length))
            if data:
                self.write(p, data)
            if os.environ.get('SG_LOG') == '1':
                print('  mmap(fd=%d, len=%d, off=%d) -> %#x' % (fd, length, off, p))
            return p
        if name == '_munmap':
            return 0
        if name == '_access':
            path = self.cstr(args[0])
            return 0 if os.path.exists(path) else -1
        if name == '_fread':
            f = self.files.get(args[3])
            if not f:
                return 0
            b = f.read(args[1] * args[2])
            self.write(args[0], b)
            return len(b) // max(args[1], 1)
        if name == '_fseek':
            f = self.files.get(args[0])
            if f:
                f.seek(args[1], args[2])
            return 0
        if name == '_ftell':
            f = self.files.get(args[0])
            return f.tell() if f else 0
        if name == '_NSSearchPathForDirectoriesInDomains':
            # return an array with one path
            path = self.new_string(APPDIR)
            return self.new_array([path])
        # default: zero
        return 0

    def msg_send(self, recv, sel_addr, args):
        sel = self.cstr(sel_addr)
        self.msg_count += 1
        if os.environ.get('SG_MSGS') == '1':
            print('  MSG %s recv=%#x' % (sel, recv))
        if self.trace and self.msg_count < 2000:
            print('  MSG', sel)
        # class methods (recv is a fake class or nil)
        if sel == 'class':
            return self.new_obj(7)
        if sel == 'bundleForClass:':
            return self.new_obj(1, self.cstring(APPDIR))
        if sel == 'bundlePath':
            t, p = self.obj(recv)
            if t == 1:
                return self.new_string(self.cstr(p))
            return self.new_string(APPDIR)
        if sel == 'hasSuffix:':
            t, p = self.obj(recv)
            s = self.cstr(p) if t == 2 else ''
            suffix = self.argstr(args[0]) if args else ''
            return 1 if s.endswith(suffix) else 0
        if sel == 'length':
            t, p = self.obj(recv)
            if t == 2:
                return len(self.cstr(p).encode('utf-8'))
            if t == 6:
                return 0
            return 0
        if sel == 'count':
            return self.obj_count(recv)
        if sel == 'NSDictionary2HashMap:' and getattr(self, 'hashmap_override', None):
            if os.environ.get('SG_MSGS') == '1':
                print('    -> hashmap_override %#x' % self.hashmap_override)
            return self.hashmap_override
        if sel == 'objectForKey:':
            t, p = self.obj(recv)
            want = self.argstr(args[0]) if args else ''
            if t == 4:
                n = struct.unpack('<Q', self.uc.mem_read(p, 8))[0]
                for i in range(n):
                    k, v = struct.unpack('<QQ', self.uc.mem_read(p + 8 + i * 16, 16))
                    kt, kp = self.obj(k)
                    ks = self.cstr(kp) if kt == 2 else self.cstr(k)
                    if ks == want:
                        return v
            return 0
        if sel == 'isKindOfClass:':
            return 1
        if sel == 'uppercaseString':
            t, p = self.obj(recv)
            s = self.cstr(p) if t == 2 else ''
            return self.new_string(s.upper())
        if sel == 'lowercaseString':
            t, p = self.obj(recv)
            s = self.cstr(p) if t == 2 else ''
            return self.new_string(s.lower())
        if sel == 'countByEnumeratingWithState:objects:count:':
            # NSFastEnumerationState { state; id *itemsPtr; ulong *mutationsPtr; ulong extra[5] }
            t, p = self.obj(recv)
            st, items_ptr, mut_ptr = args[0], args[1], args[2]
            cur = struct.unpack('<Q', self.uc.mem_read(st, 8))[0]
            if cur:
                self.write(st, struct.pack('<Q', 0))
                return 0
            keys = []
            if t == 4:
                n = struct.unpack('<Q', self.uc.mem_read(p, 8))[0]
                for i in range(n):
                    k, v = struct.unpack('<QQ', self.uc.mem_read(p + 8 + i * 16, 16))
                    keys.append(k)
            elif t == 3:
                n = struct.unpack('<Q', self.uc.mem_read(p, 8))[0]
                keys = list(struct.unpack('<%dQ' % n, self.uc.mem_read(p + 8, 8 * n)))
            arr = self.alloc(b''.join(struct.pack('<Q', x) for x in keys)) if keys else self.alloc(b'\0' * 8)
            self.write(items_ptr, struct.pack('<Q', arr))
            self.write(mut_ptr, struct.pack('<Q', 0x12345678))
            self.write(st, struct.pack('<Q', 1))
            return len(keys)
        if sel == 'objectAtIndex:':
            t, p = self.obj(recv)
            if t == 3:
                idx = args[0]
                return struct.unpack('<Q', self.uc.mem_read(p + 8 + idx * 8, 8))[0]
            return 0
        if sel == 'getSgRootPath':
            return self.new_string(APPDIR)
        if sel == 'getApplicaitonFilePath':
            return self.new_string(APPDIR)
        if sel == 'getInitConfig:withAppPath:':
            # real IMP 0x10491d024: builds config path, checks fileExistsAtPath:
            config = self.cstr(args[0]) if args else ''
            apppath = self.cstr(args[1]) if len(args) > 1 else ''
            cand = os.path.join(apppath, config) if config else apppath
            if os.environ.get('SG_MSGS') == '1':
                print('  getInitConfig(%r, %r) -> %r exists=%s' % (config, apppath, cand, os.path.exists(cand)))
            if cand and os.path.exists(cand):
                return self.new_string(cand)
            return 0
        if sel == 'cStringUsingEncoding:':
            t, p = self.obj(recv)
            if t == 2:
                return p
            return self.cstring('')
        if sel == 'UTF8String':
            t, p = self.obj(recv)
            return p if t == 2 else self.cstring('')
        if sel == 'isEqualToString:':
            t, p = self.obj(recv)
            s = self.cstr(p) if t == 2 else ''
            return 1 if s == (self.argstr(args[0]) if args else '') else 0
        if sel == 'fileExistsAtPath:':
            path = self.argstr(args[0]) if args else ''
            if os.environ.get('SG_MSGS') == '1' or os.environ.get('SG_LOG') == '1':
                print('  fileExistsAtPath(%r)' % path)
            return 1 if path and os.path.exists(path) else 0
        if sel in ('stringWithContentsOfFile:encoding:error:', 'stringWithContentsOfFile:usedEncoding:error:'):
            path = self.argstr(args[0]) if args else ''
            try:
                data = open(path, 'rb').read()
            except Exception:
                return 0
            return self.new_string(data.decode('utf-8', 'replace'))
        if sel in ('dataWithContentsOfFile:', 'dataWithContentsOfFile:options:error:'):
            path = self.argstr(args[0]) if args else ''
            try:
                data = open(path, 'rb').read()
            except Exception:
                return 0
            return self.new_data(data)
        if sel == 'stringByAppendingPathComponent:':
            t, p = self.obj(recv)
            s = self.cstr(p) if t == 2 else ''
            return self.new_string(s + '/' + (self.argstr(args[0]) if args else ''))
        if sel == 'stringWithFormat:':
            return self.new_string('')
        if sel in ('retain', 'autorelease', 'copy', 'mutableCopy'):
            return recv
        if sel in ('release', 'dealloc'):
            return 0
        if sel == 'alloc':
            return self.new_obj(8)
        if sel == 'init':
            return recv
        if sel == 'description':
            return self.new_string('')
        # default: nil
        return 0

    # -- run ---------------------------------------------------------------

    def call(self, addr, x0=0, x1=0, x2=0, x3=0, x4=0, x5=0, x6=0, x7=0,
             timeout=0, count=0):
        uc = self.uc
        sp = STACK_BASE + STACK_SIZE - 0x1000
        uc.reg_write(UC_ARM64_REG_SP, sp)
        for reg, val in (
            (UC_ARM64_REG_X0, x0), (UC_ARM64_REG_X1, x1),
            (UC_ARM64_REG_X2, x2), (UC_ARM64_REG_X3, x3),
            (UC_ARM64_REG_X4, x4), (UC_ARM64_REG_X5, x5),
            (UC_ARM64_REG_X6, x6), (UC_ARM64_REG_X7, x7),
        ):
            uc.reg_write(reg, val)
        uc.reg_write(UC_ARM64_REG_LR, RET_MAGIC)
        uc.reg_write(UC_ARM64_REG_PC, addr)
        try:
            if count:
                uc.emu_start(addr, RET_MAGIC, count=count)
            elif timeout:
                uc.emu_start(addr, RET_MAGIC, timeout=timeout)
            else:
                uc.emu_start(addr, RET_MAGIC, count=5_000_000)
        except unicorn.UcError as e:
            pc = uc.reg_read(UC_ARM64_REG_PC)
            nm = self.name_of_stub.get(pc)
            print('!! UcError', e, 'pc=%#x' % pc, 'stub=%s' % nm)
            return None
        return uc.reg_read(UC_ARM64_REG_X0)


if __name__ == '__main__':
    e = Emu()
    print('segments mapped, stubs', len(e.stub_of))
    # privateInitialize:
    r = e.call(0x10491d4d0, x0=e.new_obj(7), x1=0)
    print('privateInitialize ->', r)
    print('global 0x10e7a6a48 =', hex(struct.unpack('<Q', e.read(0x10e7a6a48, 8))[0]))
