import struct
import sys

sys.path.insert(0, 'tools')
import disas

TEXT_VM = 0x100000000
TEXT_SIZE = 0xc96c000
DATA_CONST_VM, DATA_CONST_OFF, DATA_CONST_SIZE = 0x10c96c000, 0xc96c000, 0x5a0000
DATA_VM, DATA_OFF, DATA_SIZE = 0x10cf0c000, 0xcf0c000, 0xdec000

data = open(disas.BIN, 'rb').read()


def vm_of_file(off):
    if off < TEXT_SIZE:
        return TEXT_VM + off
    if DATA_CONST_OFF <= off < DATA_CONST_OFF + DATA_CONST_SIZE:
        return DATA_CONST_VM + (off - DATA_CONST_OFF)
    if DATA_OFF <= off < DATA_OFF + DATA_SIZE:
        return DATA_VM + (off - DATA_OFF)
    return None


target = sys.argv[1]
idx = data.find(target.encode())
vm = TEXT_VM + idx
print(f'target {target} vm={vm:#x}')

# find CFString objects pointing at vm
objs = []
for off in range(DATA_CONST_OFF, DATA_CONST_OFF + DATA_CONST_SIZE - 8, 8):
    if struct.unpack_from('<Q', data, off)[0] == vm:
        objs.append(DATA_CONST_VM + (off - DATA_CONST_OFF))
for off in range(DATA_OFF, DATA_OFF + DATA_SIZE - 8, 8):
    if struct.unpack_from('<Q', data, off)[0] == vm:
        objs.append(DATA_VM + (off - DATA_OFF))

print('cfstring objects', [hex(o) for o in objs])

objset = set(objs)
hits = []
for off in range(0, TEXT_SIZE - 8, 4):
    w1 = struct.unpack_from('<I', data, off)[0]
    if (w1 & 0x9F000000) != 0x90000000:
        continue
    rd = w1 & 0x1F
    immlo = (w1 >> 29) & 0x3
    immhi = (w1 >> 5) & 0x7FFFF
    imm = (immhi << 2) | immlo
    if imm & 0x100000:
        imm -= 0x200000
    page = ((TEXT_VM + off) & ~0xFFF) + (imm << 12)
    w2 = struct.unpack_from('<I', data, off + 4)[0]
    if (w2 & 0xFF800000) != 0x91000000:
        continue
    if ((w2 >> 5) & 0x1F) != rd:
        continue
    imm12 = (w2 >> 10) & 0xFFF
    if page + imm12 in objset:
        hits.append(TEXT_VM + off)

print('refs', len(hits), [hex(h) for h in hits[:10]])
for h in hits[:4]:
    print('  ', hex(h), disas.sym_at(h, tol=0x8000))
