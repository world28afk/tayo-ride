"""Patch a Mach-O dylib built for arm64-macos into an arm64-ios dylib.

Zig's Mach-O linker crashes when linking the iOS target against a hand written
.tbd, but the macOS target links fine against zig's bundled libSystem stub.
arm64 macOS and arm64 iOS share the same ABI, and /usr/lib/libSystem.B.dylib
exists on both, so the only thing that has to change is the platform recorded
in LC_BUILD_VERSION (or LC_VERSION_MIN_MACOSX).
"""

import struct
import sys

LC_BUILD_VERSION = 0x32
LC_VERSION_MIN_MACOSX = 0x24
LC_VERSION_MIN_IPHONEOS = 0x25

PLATFORM_MACOS = 1
PLATFORM_IOS = 2


def patch(path, minos=(15, 0, 0)):
    data = bytearray(open(path, 'rb').read())
    magic = struct.unpack('<I', data[:4])[0]
    assert magic == 0xfeedfacf, 'not thin arm64 mach-o'
    ncmds = struct.unpack('<I', data[16:20])[0]
    off = 32
    done = []
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack('<II', data[off:off + 8])
        if cmd == LC_BUILD_VERSION:
            platform, minos_v, sdk = struct.unpack('<III', data[off + 8:off + 20])
            ntools = struct.unpack('<I', data[off + 20:off + 24])[0]
            new_minos = (minos[0] << 16) | (minos[1] << 8) | minos[2]
            struct.pack_into('<III', data, off + 8, PLATFORM_IOS, new_minos, sdk)
            done.append('LC_BUILD_VERSION platform %d->%d minos %#x->%#x sdk %#x tools %d'
                        % (platform, PLATFORM_IOS, minos_v, new_minos, sdk, ntools))
        elif cmd == LC_VERSION_MIN_MACOSX:
            version, sdk = struct.unpack('<II', data[off + 8:off + 16])
            new_minos = (minos[0] << 16) | (minos[1] << 8) | minos[2]
            struct.pack_into('<II', data, off + 8, new_minos, sdk)
            done.append('LC_VERSION_MIN_MACOSX -> LC_VERSION_MIN_IPHONEOS')
            struct.pack_into('<I', data, off, LC_VERSION_MIN_IPHONEOS)
        off += cmdsize
    if not done:
        raise SystemExit('no build-version load command found')
    open(path, 'wb').write(data)
    for d in done:
        print('patched:', d)


if __name__ == '__main__':
    patch(sys.argv[1])
