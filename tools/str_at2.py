import sys
import struct
sys.path.insert(0, 'tools')
import disas


def rd(addr, n=64):
    return disas.read_at(addr, n)


def cstr(addr, n=400):
    b = rd(addr, n)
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


for h in [int(x, 16) for x in sys.argv[1:]]:
    print('=' * 10, hex(h))
    b = rd(h, 64)
    print(' raw', b.hex())
    for off in range(0, 48, 8):
        if off + 8 > len(b):
            break
        p = struct.unpack('<Q', b[off:off + 8])[0]
        s = cstr(p) if 0x100000000 <= p < 0x120000000 else None
        print('  off', off, hex(p), s)
    s = cstr(h)
    print('  direct:', s)
