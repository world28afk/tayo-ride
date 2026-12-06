"""Verify the repacked IPA: dylib present, LC_LOAD_DYLIB injected, plist patched."""

import plistlib
import struct
import sys
import zipfile

ipa = sys.argv[1] if len(sys.argv) > 1 else 'dist/com.tayo.msbox_1.67_signcapture.ipa'
z = zipfile.ZipFile(ipa)
names = z.namelist()
apps = sorted({n.split('/')[1] for n in names if n.startswith('Payload/') and n.count('/') >= 2})
app = 'Payload/' + apps[0]
print('ipa     :', ipa)
print('app     :', app)
print('entries :', len(names))

dylibs = [n for n in names if n.endswith('SignCapture.dylib')]
print('dylib   :', dylibs, [z.getinfo(n).file_size for n in dylibs])

plist = plistlib.loads(z.read(app + '/Info.plist'))
print('plist   : UIFileSharingEnabled=%s LSSupportsOpeningDocumentsInPlace=%s'
      % (plist.get('UIFileSharingEnabled'), plist.get('LSSupportsOpeningDocumentsInPlace')))
exe = app + '/' + plist['CFBundleExecutable']

with z.open(exe) as f:
    head = f.read(0x40000)
magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, res = struct.unpack('<IiiIIIII', head[:32])
print('exe     : magic=%#x filetype=%d ncmds=%d sizeofcmds=%#x' % (magic, filetype, ncmds, sizeofcmds))
off = 32
found = []
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack('<II', head[off:off + 8])
    if cmd in (0xC, 0x18, 0x1F, 0x8000001F):
        no = struct.unpack('<I', head[off + 8:off + 12])[0]
        found.append(head[off + no:off + cmdsize].split(b'\x00')[0].decode())
    off += cmdsize
print('injected:', [f for f in found if 'SignCapture' in f])
ok = bool(dylibs) and any('SignCapture' in f for f in found) and plist.get('UIFileSharingEnabled')
print('RESULT  :', 'OK' if ok else 'INCOMPLETE')
