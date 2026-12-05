import sys
import struct
import bisect
import io
sys.path.insert(0, 'tools')
import macho_binds as MB

data = open(MB.BIN, 'rb').read()

sym = []
for line in io.open('analysis/out/symbols.tsv', encoding='utf-8', errors='replace'):
    p = line.rstrip().split('\t')
    if len(p) >= 4:
        try:
            sym.append((int(p[0], 16), p[3]))
        except Exception:
            pass
sym.sort()
addrs = [a for a, _ in sym]


def name_of(a):
    i = bisect.bisect_right(addrs, a) - 1
    if i < 0:
        return '?'
    return sym[i][1]


def vm2off(a):
    for name, vm, vsize, off, fsize, sects in MB.SEGS:
        if vm <= a < vm + vsize:
            return off + (a - vm)
    return None


# dispatch table
TBL = 0x10dc2e620
print('dispatch table @ %#x' % TBL)
for i in range(0x20):
    fo = vm2off(TBL + i * 8)
    ptr = struct.unpack_from('<Q', data, fo)[0]
    if ptr:
        print('  [%#04x] %#x %s' % (i, ptr, name_of(ptr)))

# disassemble lvm_signature bytecode records
BC = 0x10dc2f93a
print('\nlvm_signature bytecode @ %#x' % BC)
for rec in range(24):
    fo = vm2off(BC + rec * 16)
    b = data[fo:fo + 16]
    op = b[0]
    print('  %3d op=%#04x %s' % (rec, op, b.hex()))
