#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Second-stage sign probe: enumerate realistic mPaaS v1 sign content sets.

The gateway returns Result-Status 7002 for a wrong sign, 7003 for a stale ts and
7014 for an empty sign.  Any other status means the candidate matched.
"""
import argparse
import hashlib
import hmac
import json
import os
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mgw_login_try as M

APPKEY = 'ALIPUBF8E25C4190939_IOS'
APPID = 'ALIPUBF8E25C4190939'

# headers that mPaaS carries as rpc params (superset, from de2.java + HAR)
SIGNABLE = [
    'appid', 'platform', 'workspaceid', 'productid', 'version', 'did',
    'x-request-deviceid', 'x-request-devicemodel', 'x-request-appversion',
    'x-app-sys-id', 'user-agent', 'accept-language', 'operation-type', 'ts',
    'signtype', 'retryable2', 'content-type', 'accept-encoding', 'rpcid',
    'traceid', 'x-mgs-encryption', 'x-content-encoding', 'uuid',
    'productversion',
]


def md5(s):
    return hashlib.md5(s.encode() if isinstance(s, str) else s).hexdigest()


def variants(content):
    yield 'md5(c+key)', md5(content + APPKEY)
    yield 'md5(key+c)', md5(APPKEY + content)
    yield 'md5(c)', md5(content)
    yield 'md5(c+appid)', md5(content + APPID)
    yield 'hmac_md5(key,c)', hmac.new(APPKEY.encode(), content.encode(), hashlib.md5).hexdigest()
    yield 'hmac_md5(c,key)', hmac.new(content.encode(), APPKEY.encode(), hashlib.md5).hexdigest()
    yield 'md5(c+key)upper', md5(content + APPKEY).upper()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--body', default='operationType=com.tayo.msbox.login&requestData=[]')
    ap.add_argument('--limit', type=int, default=60)
    args = ap.parse_args()

    hdr, _ = M.load_capture()
    body = M.envelope(os.urandom(16), args.body.encode())
    ts = M.b62encode(int(time.time() * 1000))

    base = {k: v for k, v in hdr.items() if k.lower() != 'content-length'}
    base['ts'] = ts
    base.pop('sign', None)

    # body params as the app sees them (raw, unescaped)
    body_params = {}
    for part in args.body.split('&'):
        if '=' in part:
            k, v = part.split('=', 1)
            body_params[k] = urllib.parse.unquote(v)

    sets = {}
    sets['body'] = dict(body_params)
    sets['hdrs'] = {k: base[k] for k in SIGNABLE if k in base}
    m = dict(sets['hdrs'])
    m.update(body_params)
    sets['hdrs+body'] = m
    m2 = dict(sets['hdrs'])
    m2.pop('uuid', None)
    m2.pop('productversion', None)
    m2.update(body_params)
    sets['hdrs2+body'] = m2
    sets['hdrs_min'] = {k: base[k] for k in
                        ('appid', 'did', 'operation-type', 'productid', 'ts',
                         'uuid', 'workspaceid', 'x-request-deviceid') if k in base}
    m3 = dict(sets['hdrs_min'])
    m3.update(body_params)
    sets['hdrs_min+body'] = m3

    conn = M.Conn() if hasattr(M, 'Conn') else None
    import mgw_sign_probe as P
    conn = P.Conn()

    n = 0
    for sname, d in sets.items():
        keys = sorted(d)
        raw = '&'.join('%s=%s' % (k, d[k]) for k in keys)
        esc = '&'.join('%s=%s' % (k, urllib.parse.quote(d[k], safe='')) for k in keys)
        for cname, content in (('raw', raw), ('esc', esc)):
            for vname, sign in variants(content):
                if n >= args.limit:
                    print('limit reached')
                    return
                n += 1
                h = dict(base)
                h['sign'] = sign
                code, hs, data = conn.post(body, h)
                st = hs.get('result-status')
                memo = urllib.parse.unquote(hs.get('memo', ''))
                print('%-14s %-3s %-18s status=%-5s %s' % (sname, cname, vname, st, memo))
                if st not in ('7002', '7003', '7014', None):
                    print('MATCH! set=%s enc=%s alg=%s' % (sname, cname, vname))
                    print('content=%r' % content)
                    print('sign=%s' % sign)
                    return


if __name__ == '__main__':
    main()
