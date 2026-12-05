#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Probe the SG sign core directly.

Builds the {map, appKey, mask, signType, 0} struct by hand and calls
_CMa000Hi4yMGFVs(0x29cd, &struct, &outLen).
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sg_unicorn as S

CORE = 0x10495cda4
ECP = 0x10490d450


def build_hashmap(e, pairs):
    hm = e.call(0x1048ff6ac)
    if not hm:
        return None
    for k, v in pairs:
        kc = e.cstring(k)
        vc = e.cstring(v)
        pp = e.alloc(struct.pack('<Q', vc))
        e.call(0x1048ffae8, x0=hm, x1=kc, x2=pp, x3=1)
    return hm


def main():
    content = sys.argv[1] if len(sys.argv) > 1 else 'ts=Q91R9cK'
    e = S.Emu()
    r = e.call(0x10491d4d0, x0=e.new_obj(9), x1=e.cstring('privateInitialize:'), x2=0)
    g = struct.unpack('<Q', e.read(0x10e7a6a48, 8))[0]
    print('init', r, 'global', hex(g))
    print('map420', hex(struct.unpack('<Q', e.read(0x10e7aa420, 8))[0]))
    print('map428', hex(struct.unpack('<Q', e.read(0x10e7aa428, 8))[0]))

    hm = build_hashmap(e, [('INPUT', content)])
    print('hm', hex(hm) if hm else hm)
    ak = e.cstring('ALIPUBF8E25C4190939_IOS')
    mask = e.cstring('')
    st = e.alloc(struct.pack('<QQQII', hm, ak, mask, 4, 0))
    outlen = e.alloc(struct.pack('<Q', 0))
    r = e.call(CORE, x0=0x29cd, x1=st, x2=outlen)
    print('core ret', hex(r) if r is not None else None)
    try:
        ol = struct.unpack('<Q', e.read(outlen, 8))[0]
        print('outlen', ol)
    except Exception as ex:
        print('outlen err', ex)
    if r:
        try:
            print('out', bytes(e.read(r, 64)).hex())
            print('outcstr', e.cstr(r, 128))
        except Exception as ex:
            print('out err', ex)

    # also probe the map lookup itself
    o2 = e.alloc(struct.pack('<Q', 0))
    r2 = e.call(ECP, x0=0x10e7aa420, x1=1, x2=7, x3=1, x4=0, x5=o2)
    print('ecp(420) ret', hex(r2) if r2 is not None else None, 'out', hex(struct.unpack('<Q', e.read(o2, 8))[0]))
    o3 = e.alloc(struct.pack('<Q', 0))
    r3 = e.call(ECP, x0=0x10e7aa428, x1=1, x2=7, x3=1, x4=0, x5=o3)
    print('ecp(428) ret', hex(r3) if r3 is not None else None, 'out', hex(struct.unpack('<Q', e.read(o3, 8))[0]))


if __name__ == '__main__':
    main()
