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


# dump the datastore registry table around the known entries
base = 0x10f1a6200
fo = vm2off(base)
print('table dump from %#x' % base)
for i in range(0, 0x280, 16):
    a = base + i
    p0, p1 = struct.unpack_from('<QQ', data, fo + i)
    print('%#x: %#018x %#018x' % (a, p0, p1))
