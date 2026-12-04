#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Search bundle + main binary for embedded public keys / pubkey references."""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = os.path.join(ROOT, 'analysis', 'tayo', 'Payload', '升仕智能.app')

PATS = [
    b'MIIBIjANBgkqhkiG9w0BAQEF',
    b'MIIBCgKCAQEA',
    b'MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQ',
    b'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE',
    b'BEGIN PUBLIC KEY',
    b'BEGIN RSA PUBLIC',
    b'PubKey',
    b'pubKey',
    b'publicKey',
    b'rsaPubKey',
    b'gmRootCert',
]


def scan_file(p, maxsize=600 * 1024 * 1024):
    try:
        if os.path.getsize(p) > maxsize:
            return []
    except Exception:
        return []
    try:
        d = open(p, 'rb').read()
    except Exception:
        return []
    hits = []
    for pat in PATS:
        i = d.find(pat)
        cnt = 0
        while i >= 0 and cnt < 6:
            hits.append((pat.decode(), i, d[max(0, i - 60):i + 180]))
            i = d.find(pat, i + 1)
            cnt += 1
    return hits


def main():
    for root, dirs, files in os.walk(BASE):
        for f in files:
            p = os.path.join(root, f)
            hs = scan_file(p)
            if hs:
                print('### %s (%d bytes)' % (p.replace(BASE, '.'), os.path.getsize(p)))
                for pat, off, ctx in hs:
                    txt = ''.join(chr(c) if 32 <= c < 127 else '.' for c in ctx)
                    print('  %-24s @0x%x %s' % (pat, off, txt))


if __name__ == '__main__':
    main()
