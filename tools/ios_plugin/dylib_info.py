import struct
import sys

path = sys.argv[1]
data = open(path, 'rb').read()
ncmds = struct.unpack('<I', data[16:20])[0]
off = 32
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack('<II', data[off:off + 8])
    if cmd == 0xD:
        no = struct.unpack('<I', data[off + 8:off + 12])[0]
        print('LC_ID_DYLIB  ', data[off + no:off + cmdsize].split(b'\x00')[0].decode())
    elif cmd == 0x32:
        plat, minos, sdk, ntools = struct.unpack('<IIII', data[off + 8:off + 24])
        print('LC_BUILD_VER platform=%d (2=iOS) minos=%d.%d.%d sdk=%#x tools=%d'
              % (plat, minos >> 16, (minos >> 8) & 0xff, minos & 0xff, sdk, ntools))
    elif cmd in (0xC, 0x18, 0x1F, 0x8000001F):
        no = struct.unpack('<I', data[off + 8:off + 12])[0]
        print('LC_LOAD_DYLIB', data[off + no:off + cmdsize].split(b'\x00')[0].decode())
    off += cmdsize
