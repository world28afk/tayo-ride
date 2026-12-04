import os
import struct
import sys

payload = os.path.join('analysis', 'tayo', 'Payload')
app = None
for name in os.listdir(payload):
    if name.endswith('.app'):
        app = os.path.join(payload, name)
        break
# main binary name = bundle executable
import plistlib
info = plistlib.load(open(os.path.join(app, 'Info.plist'), 'rb'))
exe = info['CFBundleExecutable']
path = os.path.join(app, exe)
print('bin', path)

f = open(path, 'rb')
data = f.read(0x8000)
magic = struct.unpack('<I', data[:4])[0]
print('magic', hex(magic))
ncmds = struct.unpack('<I', data[16:20])[0]
off = 32
segs = []
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack('<II', data[off:off + 8])
    if cmd == 0x19:
        segname = data[off + 8:off + 24].split(b'\0')[0].decode()
        vmaddr, vmsize, fileoff, filesize = struct.unpack('<QQQQ', data[off + 24:off + 56])
        segs.append((segname, vmaddr, vmsize, fileoff, filesize))
        print(f'{segname:16s} vm={hex(vmaddr)} size={hex(vmsize)} off={hex(fileoff)} fsize={hex(filesize)}')
    off += cmdsize

# read target
for target in [0x10edaa5b6, 0x10edaa5c4, 0x10edaa5da, 0x10edaa5ee]:
    for segname, vmaddr, vmsize, fileoff, filesize in segs:
        if vmaddr <= target < vmaddr + filesize:
            f.seek(fileoff + (target - vmaddr))
            b = f.read(40)
            print(hex(target), segname, b)
            break
