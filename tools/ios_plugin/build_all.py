"""One-shot build: SignCapture.c -> iOS arm64 dylib -> injected IPA.

    python tools/ios_plugin/build_all.py

Steps
  1. zig cc -target aarch64-macos  (iOS target crashes zig's linker on the
     hand-written .tbd, macOS links fine; arm64 ABI is identical)
  2. patch LC_BUILD_VERSION platform MACOS(1) -> IOS(2), minos 15.0
  3. inject LC_LOAD_DYLIB into the app binary and repack the IPA
"""

import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
ZIG = os.path.join(os.path.dirname(sys.executable), 'Lib', 'site-packages', 'ziglang', 'zig.exe')
if not os.path.exists(ZIG):
    ZIG = 'zig'

SRC = os.path.join(HERE, 'SignCapture.c')
BUILD = os.path.join(HERE, 'build')
OUT = os.path.join(BUILD, 'SignCapture.dylib')
MAC = os.path.join(BUILD, 'SignCapture.macos.dylib')


def run(cmd, **kw):
    print('>', ' '.join(cmd))
    p = subprocess.run(cmd, cwd=ROOT, **kw)
    if p.returncode != 0:
        raise SystemExit('command failed: %s' % ' '.join(cmd))


def main():
    os.makedirs(BUILD, exist_ok=True)
    run([ZIG, 'cc', '-target', 'aarch64-macos.11.0', '-dynamiclib', '-O2',
         '-Wl,-install_name,@executable_path/Frameworks/SignCapture.dylib',
         '-o', MAC, SRC])

    sys.path.insert(0, HERE)
    from patch_platform import patch
    shutil.copyfile(MAC, OUT)
    patch(OUT)

    run([sys.executable, os.path.join(HERE, 'inject_ipa.py')])


if __name__ == '__main__':
    main()
