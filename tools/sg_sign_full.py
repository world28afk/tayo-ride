#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Full SG sign harness with the key material staged in the SG root.

Why this exists: `privateInitialize:` builds its root from
`getSgRootPath`; if that dir has no `abs_1222.jpg` / `yw_1222.jpg`,
SecurityGuard never loads the white-box key and `signRequest` returns 0.
This script stages the two images into a temp SG root, runs init, then
runs the sign core and prints the result.

Usage:
  python tools/sg_sign_full.py "ts=Q91R9cK"
  python tools/sg_sign_full.py --appkey ALIPUBF8E25C4190939_IOS "a=b&c=d"
"""
import os
import shutil
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sg_unicorn as S
import macho_binds as MB


def stage_root():
    root = os.path.join(os.environ.get('TEMP', '/tmp'), 'tayo_sgroot')
    os.makedirs(root, exist_ok=True)
    for n in ('abs_1222.jpg', 'yw_1222.jpg'):
        src = os.path.join(MB.APPDIR, n)
        dst = os.path.join(root, n)
        if os.path.exists(src):
            shutil.copy2(src, dst)
    cfg = os.path.join(root, 'SG_FAST_CONFIG')
    if not os.path.exists(cfg):
        open(cfg, 'wb').close()
    return root


def main():
    args = [a for a in sys.argv[1:]]
    appkey = 'ALIPUBF8E25C4190939_IOS'
    if '--appkey' in args:
        i = args.index('--appkey')
        appkey = args[i + 1]
        del args[i:i + 2]
    content = args[0] if args else 'ts=Q91R9cK'

    root = stage_root()
    e = S.Emu()
    orig = e.msg_send

    def msg(recv, sel_addr, args):
        if e.cstr(sel_addr) == 'getSgRootPath':
            return e.new_string(root)
        return orig(recv, sel_addr, args)

    e.msg_send = msg

    r = e.call(0x10491d4d0, x0=e.new_obj(9), x1=e.cstring('privateInitialize:'), x2=0)
    g = struct.unpack('<Q', e.read(0x10e7a6a48, 8))[0]
    print('init ->', r, ' global', hex(g))

    hm = e.call(0x1048ff6ac)
    kc = e.cstring('INPUT')
    vc = e.cstring(content)
    pp = e.alloc(struct.pack('<Q', vc))
    e.call(0x1048ffae8, x0=hm, x1=kc, x2=pp, x3=1)
    e.hashmap_override = hm
    ak = e.new_string(appkey)
    sel = e.cstring('callCoreSignFunctionsWithArray:appKey:signType:mask:')
    out = e.call(0x104917490, x0=e.new_obj(9), x1=sel,
                 x2=e.new_dict([(e.new_string('input'), e.new_string(content))]),
                 x3=ak, x4=4, x5=0)
    print('sign ->', out)
    if out:
        t, p = e.obj(out)
        print('  type', t, 'val', e.cstr(p, 200) if t == 2 else bytes(e.read(p, 64)).hex())
    return out


if __name__ == '__main__':
    main()
