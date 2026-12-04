import struct, sys, re
from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM

BIN = r'analysis/tayo/Payload/升仕智能.app/升仕智能'
SEGS = [
    ('__TEXT', 0x100000000, 0xc96c000, 0x0),
    ('__DATA_CONST', 0x10c96c000, 0x5a0000, 0xc96c000),
    ('__DATA', 0x10cf0c000, 0xdec000, 0xcf0c000),
    ('__LINKEDIT', 0x10edf4000, 0x89be420, 0xdcfc000),
]
_f = open(BIN, 'rb')

def read_at(addr, n=256):
    for name, vm, size, off in SEGS:
        if vm <= addr < vm + size:
            _f.seek(off + (addr - vm))
            return _f.read(n)
    return b''

def clean(b):
    i = 0
    while i < len(b) and (b[i] == 0 or b[i] < 9 or (13 < b[i] < 32)):
        i += 1
    b = b[i:]
    z = b.find(b'\0')
    if z >= 0:
        b = b[:z]
    try:
        s = b.decode('utf-8')
    except Exception:
        return None
    if len(s) >= 1 and all(32 <= ord(c) < 127 or c in '\n\t' for c in s):
        return s
    return None

def resolve(addr):
    for cand in (addr, addr + 8):
        s = clean(read_at(cand, 400))
        if s:
            return s
    b = read_at(addr, 40)
    if len(b) >= 24:
        for off in (16, 8, 24):
            p = struct.unpack('<Q', b[off:off + 8])[0]
            if 0x100000000 <= p < 0x120000000:
                s = clean(read_at(p, 400))
                if s:
                    return s
    return None

syms = []
for line in open('analysis/out/symbols.tsv', encoding='utf-8'):
    a, t, s, n = line.rstrip('\n').split('\t', 3)
    syms.append((int(a, 16), n))
syms.sort()
exact = {}
for a, n in syms:
    exact.setdefault(a, n)
addrs = [a for a, _ in syms]

def sym_at(a, tol=12):
    if a in exact:
        return exact[a]
    lo, hi = 0, len(addrs) - 1
    best = None
    while lo <= hi:
        mid = (lo + hi) // 2
        if addrs[mid] <= a:
            best = addrs[mid]
            lo = mid + 1
        else:
            hi = mid - 1
    if best is not None and a - best <= tol:
        return exact[best]
    return None

def next_addr(a):
    lo, hi = 0, len(addrs) - 1
    r = a + 0x2000
    while lo <= hi:
        mid = (lo + hi) // 2
        if addrs[mid] <= a:
            lo = mid + 1
        else:
            r = addrs[mid]
            hi = mid - 1
    return r

def pretty(name):
    if name.startswith('_objc_msgSend$'):
        return 'msg:' + name[len('_objc_msgSend$'):].replace('.island', '')
    if name.startswith('_$s'):
        return name
    return name

def disas(a, limit=3000, size=None):
    if size is None:
        size = min(max(next_addr(a) - a, 4), 0x8000)
    code = read_at(a, size)
    md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
    out = []
    regs = {}
    for ins in md.disasm(code, a):
        txt = f'{ins.address:#x}: {ins.mnemonic:8s} {ins.op_str}'
        m = re.match(r'x(\d+), #(0x[0-9a-f]+)$', ins.op_str)
        if ins.mnemonic == 'adrp' and m:
            regs['x' + m.group(1)] = int(m.group(2), 16)
        elif ins.mnemonic == 'add':
            m2 = re.match(r'x(\d+), x(\d+), #(0x[0-9a-f]+)$', ins.op_str)
            if m2 and ('x' + m2.group(2)) in regs:
                tgt = regs['x' + m2.group(2)] + int(m2.group(3), 16)
                s = resolve(tgt)
                if s:
                    txt += f'   ; {s[:180]!r}'
                elif tgt in exact:
                    txt += f'   ; &{pretty(exact[tgt])}'
        elif ins.mnemonic == 'bl':
            m3 = re.match(r'#(0x[0-9a-f]+)$', ins.op_str)
            if m3:
                tgt = int(m3.group(1), 16)
                s = sym_at(tgt)
                if s:
                    txt += f'   -> {pretty(s)}'
        out.append(txt)
        if len(out) >= limit:
            out.append('...')
            break
    return out

def find(pat):
    seen = set()
    r = []
    for a, n in syms:
        if pat in n and a not in seen:
            seen.add(a)
            r.append((a, n))
    return r

if __name__ == '__main__':
    pat = sys.argv[1]
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 3000
    for a, n in find(pat)[:3]:
        print('=' * 12, hex(a), n)
        print('\n'.join(disas(a, limit)))
