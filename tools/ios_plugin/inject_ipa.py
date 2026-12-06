"""Inject SignCapture.dylib into the decrypted 升仕智行 IPA (Windows, no SDK).

What it does
------------
1. pulls Info.plist + the main executable out of the source IPA
2. appends an LC_LOAD_DYLIB (@executable_path/Frameworks/SignCapture.dylib)
   into the Mach-O header padding of the main executable
3. flips UIFileSharingEnabled / LSSupportsOpeningDocumentsInPlace so the
   captured log can be pulled from the Files app / iMazing
4. adds Frameworks/SignCapture.dylib
5. streams a new IPA (original bytes for every untouched entry)

Usage:
    python tools/ios_plugin/inject_ipa.py
        [--src refer/com.tayo.msbox_1.67_decrypted.ipa]
        [--dylib tools/ios_plugin/build/SignCapture.dylib]
        [--out dist/com.tayo.msbox_1.67_signcapture.ipa]
"""

import argparse
import os
import plistlib
import shutil
import struct
import sys
import tempfile
import zipfile

LC_LOAD_DYLIB = 0xC


def first_text_section_offset(data, ncmds):
    off = 32
    best = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack('<II', data[off:off + 8])
        if cmd == 0x19:
            segname = bytes(data[off + 8:off + 24]).split(b'\x00')[0].decode('latin-1')
            fileoff = struct.unpack('<Q', data[off + 40:off + 48])[0]
            nsects = struct.unpack('<I', data[off + 64:off + 68])[0]
            if segname == '__TEXT' and nsects:
                so = off + 72
                soff = struct.unpack('<I', data[so + 48:so + 52])[0]
                best = soff if fileoff == 0 else best
        off += cmdsize
    return best


def add_dylib(path, install_name):
    with open(path, 'rb') as f:
        data = bytearray(f.read())
    magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, res = struct.unpack('<IiiIIIII', data[:32])
    assert magic == 0xFEEDFACF, 'not a thin arm64 Mach-O'
    assert filetype == 2, 'not MH_EXECUTE'

    # already injected?
    off = 32
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack('<II', data[off:off + 8])
        if cmd in (0xC, 0x18, 0x1F, 0x8000001F):
            name_off = struct.unpack('<I', data[off + 8:off + 12])[0]
            nm = bytes(data[off + name_off:off + cmdsize]).split(b'\x00')[0].decode('latin-1')
            if nm == install_name:
                print('  load command already present, skipping')
                return False
        off += cmdsize

    lc_end = 32 + sizeofcmds
    slack_at = first_text_section_offset(data, ncmds)
    if slack_at is None:
        raise SystemExit('cannot locate __TEXT section offsets')

    raw = install_name.encode('utf-8') + b'\x00'
    cmdsize = (24 + len(raw) + 7) & ~7
    if lc_end + cmdsize > slack_at:
        raise SystemExit('not enough Mach-O header padding (%#x needed, %#x free)'
                         % (cmdsize, slack_at - lc_end))

    # dylib_command: cmd, cmdsize, name.offset, timestamp, current_version, compat_version
    blob = struct.pack('<IIIIII', LC_LOAD_DYLIB, cmdsize, 24, 2, 0x10000, 0x10000)
    blob += raw + b'\x00' * (cmdsize - len(blob) - len(raw))
    data[lc_end:lc_end + cmdsize] = blob
    struct.pack_into('<II', data, 16, ncmds + 1, sizeofcmds + cmdsize)
    with open(path, 'wb') as f:
        f.write(data)
    print('  LC_LOAD_DYLIB %s added (%d bytes, slack left %#x)'
          % (install_name, cmdsize, slack_at - lc_end - cmdsize))
    return True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--src', default='refer/com.tayo.msbox_1.67_decrypted.ipa')
    ap.add_argument('--dylib', default='tools/ios_plugin/build/SignCapture.dylib')
    ap.add_argument('--out', default='dist/com.tayo.msbox_1.67_signcapture.ipa')
    args = ap.parse_args()

    src = zipfile.ZipFile(args.src)
    infos = src.infolist()
    app_dirs = sorted({n.filename.split('/')[1] for n in infos
                       if n.filename.startswith('Payload/') and n.filename.count('/') >= 2})
    if not app_dirs:
        raise SystemExit('no Payload/<app>.app in IPA')
    app = 'Payload/' + app_dirs[0]
    by_name = {n.filename: n for n in infos}

    plist_name = app + '/Info.plist'
    plist = plistlib.loads(src.read(by_name[plist_name]))
    exe_name = app + '/' + plist['CFBundleExecutable']
    print('app      :', app)
    print('executable:', plist['CFBundleExecutable'])

    tmpdir = tempfile.mkdtemp(prefix='signcap_')
    exe_tmp = os.path.join(tmpdir, 'exe')
    with src.open(by_name[exe_name]) as f, open(exe_tmp, 'wb') as g:
        shutil.copyfileobj(f, g)
    print('binary   : %d bytes' % os.path.getsize(exe_tmp))

    add_dylib(exe_tmp, '@executable_path/Frameworks/SignCapture.dylib')

    plist['UIFileSharingEnabled'] = True
    plist['LSSupportsOpeningDocumentsInPlace'] = True
    plist_bytes = plistlib.dumps(plist, fmt=plistlib.FMT_BINARY)

    dylib_name = app + '/Frameworks/SignCapture.dylib'
    dylib_size = os.path.getsize(args.dylib)
    print('dylib    : %s (%d bytes)' % (dylib_name, dylib_size))

    os.makedirs(os.path.dirname(args.out) or '.', exist_ok=True)
    replaced = {exe_name, plist_name}
    total = len(infos)
    with zipfile.ZipFile(args.out, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as dst:
        for i, info in enumerate(infos, 1):
            name = info.filename
            if name in replaced:
                zi = zipfile.ZipInfo(name, date_time=info.date_time)
                zi.external_attr = info.external_attr
                zi.compress_type = zipfile.ZIP_DEFLATED
                if name == exe_name:
                    with open(exe_tmp, 'rb') as f, dst.open(zi, 'w') as w:
                        shutil.copyfileobj(f, w, 1 << 20)
                else:
                    dst.writestr(zi, plist_bytes)
            else:
                zi = zipfile.ZipInfo(name, date_time=info.date_time)
                zi.external_attr = info.external_attr
                zi.compress_type = info.compress_type
                if info.is_dir():
                    dst.writestr(zi, b'')
                else:
                    with src.open(info) as r, dst.open(zi, 'w') as w:
                        shutil.copyfileobj(r, w, 1 << 20)
            if i % 2000 == 0:
                print('  packed %d/%d' % (i, total))
        zi = zipfile.ZipInfo(dylib_name)
        zi.compress_type = zipfile.ZIP_DEFLATED
        zi.external_attr = 0o644 << 16
        with open(args.dylib, 'rb') as f, dst.open(zi, 'w') as w:
            shutil.copyfileobj(f, w)

    shutil.rmtree(tmpdir, ignore_errors=True)
    print('done     :', args.out, '%.1f MB' % (os.path.getsize(args.out) / 1048576.0))


if __name__ == '__main__':
    main()
