#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Full Mach-O dyld binding table (slot -> symbol), cached as JSON.

macho_binds.py only covers __got / __la_symbol_ptr.  SecurityGuard also binds
plain pointers inside __DATA (e.g. 0x10dc36c10 -> _malloc), so the Unicorn
harness needs the complete dyld bind list.
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, 'analysis', 'out', 'sg', 'binds_all.json')
TMPBIN = os.path.join(os.environ.get('TEMP', '/tmp'), 'tayo_bin')


def build(force=False):
    if os.path.exists(CACHE) and not force:
        with open(CACHE, 'r', encoding='utf-8') as f:
            raw = json.load(f)
        return {int(k): v for k, v in raw.items()}
    import lief
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import macho_binds as MB
    path = TMPBIN
    if not os.path.exists(path):
        import shutil
        shutil.copy2(MB.BIN, path)
    b = lief.MachO.parse(path)[0]
    out = {}
    for bind in b.dyld_info.bindings:
        out[bind.address] = bind.symbol.name
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    with open(CACHE, 'w', encoding='utf-8') as f:
        json.dump({str(k): v for k, v in out.items()}, f)
    return out


if __name__ == '__main__':
    m = build(force='--force' in sys.argv)
    print('bindings', len(m))
    for a in (0x10dc36c10,):
        print(hex(a), m.get(a))
