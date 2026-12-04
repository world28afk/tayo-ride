#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Extract every mgw.htm request/response body from the HAR exports and
summarise the binary envelope structure."""
import io
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HARS = [f for f in os.listdir(os.path.join(ROOT, 'refer')) if f.endswith('.har')]


def to_bytes(s):
    if s is None:
        return b''
    try:
        return s.encode('latin-1')
    except Exception:
        return s.encode('utf-8')


def h3(b, i):
    return ((b[i] & 0xff) << 16) | ((b[i + 1] & 0xff) << 8) | (b[i + 2] & 0xff)


def describe(b):
    if len(b) < 12:
        return 'too-short %d' % len(b)
    out = ['len=%d d0=%d' % (len(b), b[0])]
    if b[0] == 1:
        h = h3(b, 1)
        out.append('h=%d' % h)
        if h + 8 <= len(b):
            out.append('keyblk=%d' % h)
            out.append('cipher=0x%02x' % b[h + 4])
            h2 = h3(b, h + 5)
            out.append('ctlen=%d' % h2)
            out.append('match=%s' % (h + 8 + h2 == len(b)))
    return ' '.join(out)


def main():
    for name in sorted(HARS):
        p = os.path.join(ROOT, 'refer', name)
        try:
            d = json.load(io.open(p, encoding='utf-8'))
        except Exception as e:
            print('skip', name, e)
            continue
        entries = d['log']['entries']
        n = 0
        for i, e in enumerate(entries):
            url = e['request']['url']
            if 'mgw.htm' not in url:
                continue
            n += 1
            op = ''
            for hd in e['request']['headers']:
                if hd['name'].lower() == 'operation-type':
                    op = hd['value']
            req = to_bytes((e['request'].get('postData') or {}).get('text'))
            resp = to_bytes((e['response'].get('content') or {}).get('text'))
            print('%-38s #%-4d %-46s req[%s] resp[%s]' % (
                name, i, op[:46], describe(req), describe(resp)))
        print('== %s mgw entries: %d' % (name, n))


if __name__ == '__main__':
    main()
