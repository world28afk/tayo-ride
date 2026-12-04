import struct, sys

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

for a in [0x10cd9efa0, 0x10cda98a0, 0x10cda9900, 0x10cdb6da0, 0x10cd9f8e0, 0x10cd9f5e0, 0x10cdb6dc0, 0x10cd9fce0, 0x10cdb6e80]:
    b = read_at(a, 48)
    print(hex(a), b.hex(' '))
    if len(b) >= 24:
        p = struct.unpack('<Q', b[16:24])[0]
        print('   ptr16', hex(p), repr(read_at(p, 64)))
