import sys
import struct
sys.path.insert(0, 'tools')
import macho_binds as MB

data = open(MB.BIN, 'rb').read()


def vm2off(a):
    for name, vm, vsize, off, fsize, sects in MB.SEGS:
        if vm <= a < vm + vsize:
            return off + (a - vm)
    return None


def analyze(start, label):
    fo = vm2off(start)
    magic, a, b, length, namelen, x = struct.unpack_from('<IIHIHH', data, fo)
    name = data[fo + 0x12:fo + 0x12 + namelen]
    name = ''.join(chr(c) if 32 <= c < 127 else '.' for c in name)
    print('=== %s @ %#x' % (label, start))
    print('  magic=%#x a=%#x b=%#x len=%d namelen=%d x=%#x name=%s' % (magic, a, b, length, namelen, x, name))
    jstart = fo + 0x12 + namelen
    depth = 0
    end = None
    for i in range(jstart, jstart + 300000):
        c = data[i]
        if c == 0x7b:
            depth += 1
        elif c == 0x7d:
            depth -= 1
            if depth == 0:
                end = i + 1
                break
    print('  json @ %#x len %d' % (start + (jstart - fo), end - jstart))
    bstart = end
    bend = fo + length
    print('  binary @ %#x len %d' % (start + (bstart - fo), bend - bstart))
    n = min(64, (bend - bstart) // 4)
    if n > 0:
        vals = struct.unpack_from('<%dI' % n, data, bstart)
        print('  u32[0:%d]' % n, [hex(v) for v in vals])
    return start + (bstart - fo), start + length


analyze(0x10dc2f758, 'lvm_signature')
analyze(0x10dc36de8, 'lvm_stcdatastore')
