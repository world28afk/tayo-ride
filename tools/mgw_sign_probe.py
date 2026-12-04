#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Probe the mgw gateway sign algorithm using the server as an oracle.

Oracle (observed on 2026-12-04):
    Result-Status 7003 -> sign timestamp (ts) invalid
    Result-Status 7002 -> sign verification failed
    Result-Status 7014 -> sign data empty

Strategy: send a *minimal* plaintext body that we fully control, with a fresh
`ts`, and try candidate sign values.  Anything that is not 7002/7003/7014 means
the candidate matched the gateway's algorithm.
"""
import argparse
import gzip
import hashlib
import http.client
import io
import json
import os
import ssl
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mgw_login_try as M

HOST = 'mgw.mpaas.cn-hangzhou.aliyuncs.com'
PATH = '/mgw.htm'


def md5hex(s):
    if isinstance(s, str):
        s = s.encode()
    return hashlib.md5(s).hexdigest()


def build_headers(hdr, ts, sign):
    h = {k: v for k, v in hdr.items() if k.lower() != 'content-length'}
    h['ts'] = ts
    if sign is None:
        h.pop('sign', None)
    else:
        h['sign'] = sign
    return h


class Conn:
    def __init__(self):
        self.c = None

    def post(self, body, headers):
        for attempt in range(3):
            try:
                if self.c is None:
                    ctx = ssl.create_default_context()
                    self.c = http.client.HTTPSConnection(HOST, 443, timeout=40, context=ctx)
                hh = {k: v for k, v in headers.items() if k.lower() != 'content-length'}
                hh['Content-Length'] = str(len(body))
                self.c.request('POST', PATH, body=body, headers=hh)
                r = self.c.getresponse()
                data = r.read()
                hs = {k.lower(): v for k, v in r.getheaders()}
                if r.status >= 500:
                    self.c.close()
                    self.c = None
                return r.status, hs, data
            except Exception as e:
                try:
                    self.c.close()
                except Exception:
                    pass
                self.c = None
                if attempt == 2:
                    raise
                time.sleep(0.5)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--body-mode', default='min',
                    choices=['min', 'optype', 'empty', 'login'])
    ap.add_argument('--only', default=None, help='run a single candidate by name')
    ap.add_argument('--account', default='17686931889')
    ap.add_argument('--password', default='qazxswqwe123.')
    args = ap.parse_args()

    hdr, captured = M.load_capture()
    appkey = 'ALIPUBF8E25C4190939_IOS'
    appid = 'ALIPUBF8E25C4190939'

    if args.body_mode == 'min':
        form = 'operationType=com.tayo.msbox.login&requestData=[]'
    elif args.body_mode == 'optype':
        form = 'operationType=com.tayo.msbox.login'
    elif args.body_mode == 'empty':
        form = ''
    else:
        req = {'_requestBody': {'usercode': args.account, 'password': args.password,
                                'grant_type': 'password', 'lang': 'CH', 'sys': 209,
                                'brand': 'ZONTES',
                                'deviceSign': '01:' + md5hex('aulkt2IFh3gDAHUeZdPCegeDiPhone 17 Pro1.67')}}
        j = json.dumps([req], separators=(',', ':'))
        form = 'operationType=com.tayo.msbox.login&requestData=' + urllib.parse.quote(j, safe='')

    print('plaintext body: %r' % form)
    body = M.envelope(os.urandom(16), form.encode())
    print('envelope %d bytes' % len(body))

    # candidate "content" strings the gateway may hash
    kvs = [('operationType', 'com.tayo.msbox.login'), ('requestData', '[]')]
    sorted_content = '&'.join('%s=%s' % kv for kv in kvs)
    cands = {}

    def add(name, val):
        cands[name] = val

    add('md5(content+appkey)', md5hex(sorted_content + appkey))
    add('md5(appkey+content)', md5hex(appkey + sorted_content))
    add('md5(content)', md5hex(sorted_content))
    add('md5(content+appid)', md5hex(sorted_content + appid))
    add('md5(content+&+appkey)', md5hex(sorted_content + '&' + appkey))
    add('md5(content+appkey+&)', md5hex(sorted_content + appkey + '&'))
    add('md5(content+appkey+ts)', md5hex(sorted_content + appkey))
    add('md5(content+;appkey)', md5hex(sorted_content + ';' + appkey))
    add('md5(appkey)', md5hex(appkey))
    add('zeros', '0' * 32)

    conn = Conn()
    ts = M.b62encode(int(time.time() * 1000))
    print('ts=%s' % ts)
    results = []
    for name, sign in cands.items():
        if args.only and name != args.only:
            continue
        h = build_headers(hdr, ts, sign)
        try:
            code, hs, data = conn.post(body, h)
        except Exception as e:
            print('%-26s EXC %r' % (name, e))
            continue
        st = hs.get('result-status')
        memo = urllib.parse.unquote(hs.get('memo', ''))
        print('%-26s HTTP %s status=%-5s %s  (%d bytes)' % (name, code, st, memo, len(data)))
        results.append((name, st, memo))
        if st not in ('7002', '7003', '7014', None):
            print('  >>> candidate accepted!')
            break
    print(json.dumps(results, ensure_ascii=False))


if __name__ == '__main__':
    main()
