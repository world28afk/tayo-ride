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


def parse_ds(start, label):
    fo = vm2off(start)
    magic, a, b, length, namelen, x = struct.unpack_from('<IHHHIH', data, fo)
    name = data[fo + 0x10:fo + 0x10 + namelen].decode('latin-1')
    name = ''.join(ch if 32 <= ord(ch) < 127 else '.' for ch in name)
    print('=== %s @ %#x' % (label, start))
    print('  magic=%#x a=%#x b=%#x len=%d namelen=%d x=%#x name=%r' % (magic, a, b, length, namelen, x, name))
    # JSON starts right after the name
    jstart = fo + 0x10 + namelen
    depth = 0
    end = None
    for i in range(jstart, jstart + 400000):
        c = data[i]
        if c == 0x7b:
            depth += 1
        elif c == 0x7d:
            depth -= 1
            if depth == 0:
                end = i + 1
                break
    jsonlen = end - jstart
    print('  json @ %#x len %d' % (start + (jstart - fo), jsonlen))
    # binary after json
    bstart = end
    print('  binary @ %#x (len %d)' % (start + (bstart - fo), fo + length - bstart))
    bb = data[bstart:bstart + 0x40]
    print('  bin head', bb.hex())
    # first few u32 after json
    vals = struct.unpack_from('<16I', data, bstart)
    print('  u32:', [hex(v) for v in vals])
    return start + (jstart - fo), start + (bstart - fo), start + length


parse_ds(0x10dc2f754, 'lvm_signature')
parse_ds(0x10dc36de8, 'lvm_stcdatastore')
