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


# full dispatch table
TBL = 0x10dc2e620
tfo = vm2off(TBL)
valid = set()
for i in range(0x100):
    ptr = struct.unpack_from('<Q', data, tfo + i * 8)[0]
    if ptr:
        valid.add(i)
print('valid opcodes (%d):' % len(valid), [hex(x) for x in sorted(valid)])


def scan(start_vm, length, label, thr=8):
    fo = vm2off(start_vm)
    b = data[fo:fo + length]
    best = []
    for off in range(0, 0x800):
        run = 0
        for i in range(off, len(b) - 16, 16):
            if b[i] in valid:
                run += 1
            else:
                break
        if run >= thr:
            best.append((run, off))
    best.sort(reverse=True)
    print('===', label, 'len', length)
    for run, off in best[:8]:
        print('  off=%#x run=%d' % (off, run))


scan(0x10dc2f93a, 29251, 'lvm_signature', 6)
scan(0x10dc37f2e, 51220, 'lvm_stcdatastore', 10)
