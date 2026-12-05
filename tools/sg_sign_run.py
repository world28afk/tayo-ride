#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""SG white-box sign emulator: init -> build hashmap -> core -> sign."""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sg_unicorn as S


def build_hashmap(e, pairs):
    hm = e.call(0x1048ff6ac)  # _CMa000oRKSOIhGy: empty hashmap
    if not hm:
        return None
    for k, v in pairs:
        kc = e.cstring(k)
        vc = e.cstring(v)
        pp = e.alloc(struct.pack('<Q', vc))
        e.call(0x1048ffae8, x0=hm, x1=kc, x2=pp, x3=1)  # insert
    return hm


def main():
    e = S.Emu()
    print('stubs', len(e.stub_of))
    print('init ->', e.call(0x10491d4d0, x0=e.new_obj(7), x1=0))
    print('global ->', hex(struct.unpack('<Q', e.read(0x10e7a6a48, 8))[0]))

    content = sys.argv[1] if len(sys.argv) > 1 else 'ts=Q91R9cK'
    hm = build_hashmap(e, [('INPUT', content)])
    print('hm', hex(hm) if hm else hm, 'count', struct.unpack('<I', e.read(hm + 8, 4))[0] if hm else -1)
    e.hashmap_override = hm

    appkey = e.new_string('ALIPUBF8E25C4190939_IOS')
    sign_type = 4
    sel = e.cstring('callCoreSignFunctionsWithArray:appKey:signType:mask:')
    out = e.call(0x104917490, x0=e.new_obj(9), x1=sel, x2=e.new_dict([(e.new_string('input'), e.new_string(content))]),
                 x3=appkey, x4=sign_type, x5=0)
    print('sign obj ->', hex(out) if out else out)
    if out:
        t, p = e.obj(out)
        print('  type', t, 'val', e.cstr(p) if t == 2 else bytes(e.read(p, 64)).hex())


if __name__ == '__main__':
    main()
