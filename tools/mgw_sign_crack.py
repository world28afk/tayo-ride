#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Try to reproduce the captured mgw `sign` header from the captured header set.

Oracle: HAR entry 227 of proxypin_export_2026-12-04(3).har
        sign = ebb920bed14526d9bfef31d062411ed9
        productid (appKey) = ALIPUBF8E25C4190939_IOS
"""
import hashlib
import io
import itertools
import json
import os
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HAR = os.path.join(ROOT, 'refer', 'proxypin_export_2026-12-04(3).har')
ENTRY = 227
TARGET = 'ebb920bed14526d9bfef31d062411ed9'

# keys that mPaaS puts into httpBodyParameters (candidate universes)
DE2_SET = ["appid", "platform", "workspaceid", "productid", "version", "did",
           "x-request-deviceid", "x-request-devicemodel", "x-request-appversion",
           "x-app-sys-id", "user-agent", "accept-language", "sign",
           "operation-type", "ts", "signtype", "retryable2", "content-type",
           "accept-encoding", "rpcid", "traceid", "x-mgs-encryption",
           "x-content-encoding"]


def load_headers():
    d = json.load(io.open(HAR, encoding='utf-8'))
    e = d['log']['entries'][ENTRY]
    h = {}
    order = []
    for hd in e['request']['headers']:
        k = hd['name'].lower()
        if k in h:
            continue
        h[k] = hd['value']
        order.append(k)
    return h, order


def md5(s):
    if isinstance(s, str):
        s = s.encode('utf-8')
    return hashlib.md5(s).hexdigest()


def build(h, order, keys, sep, kvsep, trailing, quote):
    parts = []
    for k in keys:
        v = h.get(k)
        if v is None:
            continue
        if quote:
            v = urllib.parse.quote(v, safe='')
        parts.append('%s%s%s' % (k, kvsep, v))
    s = sep.join(parts)
    if trailing:
        s += sep
    return s


def main():
    h, order = load_headers()
    print('headers:', json.dumps(h, ensure_ascii=False, indent=1))
    keysets = {
        'all-minus-sign': [k for k in order if k != 'sign'],
        'all-minus-sign-clen': [k for k in order if k not in ('sign', 'content-length')],
        'all-minus-sign-clen-accept': [k for k in order if k not in
                                       ('sign', 'content-length', 'accept', 'accept-encoding')],
        'de2set': [k for k in DE2_SET if k in h and k != 'sign'],
        'de2set+uuid': [k for k in DE2_SET if k in h and k != 'sign'] + ['uuid'],
        'har-minus-sign-uuid': [k for k in order if k not in ('sign', 'uuid')],
        'har-minus-sign-prodver': [k for k in order if k not in ('sign', 'productversion')],
        'har-minus-sign-uuid-prodver': [k for k in order if k not in ('sign', 'uuid', 'productversion')],
    }
    appkeys = ['ALIPUBF8E25C4190939_IOS', 'ALIPUBF8E25C4190939', '']
    tries = 0
    for name, keys in keysets.items():
        for sortmode in ('sorted', 'order'):
            kk = sorted(keys) if sortmode == 'sorted' else keys
            for sep, kvsep, trailing, quote in itertools.product(
                    ['&', ''], ['=', '='], [False, True], [False, True]):
                base = build(h, order, kk, sep, kvsep, trailing, quote)
                for ak in appkeys:
                    for pattern in ('%s%s', '%s&%s', '%s%s&', '%s%s%s'):
                        pass
                    cands = {
                        'content+key': base + ak,
                        'key+content': ak + base,
                        'content&key': base + '&' + ak if base else ak,
                        'content+key+sep': base + sep + ak,
                        'key+sep+content': ak + sep + base,
                    }
                    for cname, s in cands.items():
                        tries += 1
                        for hname, hval in (('md5', md5(s)),
                                            ('md5-upper', md5(s).upper()),
                                            ('sha1-32', hashlib.sha1(s.encode()).hexdigest()[:32])):
                            if hval == TARGET:
                                print('MATCH', name, sortmode, repr(sep), repr(kvsep),
                                      trailing, quote, cname, repr(ak))
                                print('  content =', s)
                                return
    print('no match in %d tries' % tries)


if __name__ == '__main__':
    main()
