import os
import plistlib
import sys
import zipfile

ipa = 'refer/com.tayo.msbox_1.67_decrypted.ipa'
z = zipfile.ZipFile(ipa)
names = z.namelist()
print('entries', len(names))
apps = sorted({n.split('/')[1] for n in names if n.startswith('Payload/') and '/' in n[8:]})
print('apps', apps)
app = 'Payload/' + apps[0]
plist = z.read(app + '/Info.plist')
d = plistlib.loads(plist)
print('exe', d.get('CFBundleExecutable'), 'id', d.get('CFBundleIdentifier'), 'ver', d.get('CFBundleShortVersionString'))
fw = [n for n in names if n.startswith(app + '/Frameworks/')][:10]
print('frameworks entries', len([n for n in names if n.startswith(app + '/Frameworks/')]), fw[:5])
print('file sharing', d.get('UIFileSharingEnabled'))
print('symlink-ish entries', [n for n in names if n.endswith('/') and not n.startswith('Payload/')][:5])
