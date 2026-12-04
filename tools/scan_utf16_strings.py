import struct
import sys

sys.path.insert(0, 'tools')
import disas

DATA_CONST_VM, DATA_CONST_OFF, DATA_CONST_SIZE = 0x10c96c000, 0xc96c000, 0x5a0000
DATA_VM, DATA_OFF, DATA_SIZE = 0x10cf0c000, 0xcf0c000, 0xdec000
data = open(disas.BIN, 'rb').read()


def read_vm(addr, n=64):
    for vm, off, size in [(DATA_CONST_VM, DATA_CONST_OFF, DATA_CONST_SIZE),
                          (DATA_VM, DATA_OFF, DATA_SIZE)]:
        if vm <= addr < vm + size:
            return data[off + (addr - vm): off + (addr - vm) + n]
    if 0x100000000 <= addr < 0x100000000 + 0xc96c000:
        return data[addr - 0x100000000: addr - 0x100000000 + n]
    return b''


found = []
for base, off, size in [(DATA_CONST_VM, DATA_CONST_OFF, DATA_CONST_SIZE),
                        (DATA_VM, DATA_OFF, DATA_SIZE)]:
    for i in range(0, size - 32, 8):
        chunk = data[off + i: off + i + 32]
        isa = struct.unpack_from('<Q', chunk, 0)[0]
        flags = struct.unpack_from('<Q', chunk, 8)[0]
        ptr = struct.unpack_from('<Q', chunk, 16)[0]
        length = struct.unpack_from('<Q', chunk, 24)[0]
        if isa == 0 and flags in (0x7d0, 0x7d8) and 0 < length <= 4:
            raw = read_vm(ptr, length * 2 + 2)
            text = ''
            try:
                text = raw[:length * 2].decode('utf-16-le')
            except Exception:
                text = ''
            found.append((base + i, ptr, length, text, raw.hex()))

print('utf16 short strings:', len(found))
for addr, ptr, length, text, rawhex in found[:120]:
    print(f'{addr:#x} len={length} ptr={ptr:#x} text={text!r} raw={rawhex}')
