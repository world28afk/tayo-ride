#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Third-stage sign probe: the mPaaS "trusted sign" (v2) content layout seen in
-[DTRpcOperation signRequest:] at 0x102946878:

    Operation-Type=%@   (0x10ce24e40)
    %@Request-Data=%@   (0x10ce24e60, value = base64(requestData utf8))
    %@Ts=%@             (0x10ce24e80)
"""
import base64
import hashlib
import hmac
import os
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mgw_login_try as M
import mgw_sign_probe as P

APPKEY = 'ALIPUBF8E25C4190939_IOS'
APPID = 'ALIPUBF8E25C4190939'
OP = 'com.tayo.msbox.login'


def md5(s):
    return hashlib.md5(s.encode() if isinstance(s, str) else s).hexdigest()


def main():
    hdr, _ = M.load_capture()
    body = M.envelope(os.urandom(16), ('operationType=%s&requestData=[]' % OP).encode())
    ts = M.b62encode(int(time.time() * 1000))
    base = {k: v for k, v in hdr.items() if k.lower() != 'content-length'}
    base['ts'] = ts
    base.pop('sign', None)

    rd = '[]'
    rd_b64 = base64.b64encode(rd.encode()).decode()
    rd_b64np = rd_b64.rstrip('=')

    contents = {}
    for opk in ('Operation-Type', 'operation-type', 'operationType'):
        for rdk in ('Request-Data', 'requestData', 'RequestData'):
            for tsk in ('Ts', 'ts'):
                for val in (rd_b64, rd_b64np, rd):
                    c = '%s=%s&%s=%s&%s=%s' % (opk, OP, rdk, val, tsk, ts)
                    contents['%s|%s|%s|%s' % (opk, rdk, tsk, 'b64' if val is rd_b64 else ('b64np' if val is rd_b64np else 'raw'))] = c

    conn = P.Conn()
    n = 0
    for name, c in contents.items():
        cands = [
            ('md5(c+key)', md5(c + APPKEY)),
            ('md5(key+c)', md5(APPKEY + c)),
            ('md5(c)', md5(c)),
            ('md5(c+key)up', md5(c + APPKEY).upper()),
            ('hmac(key,c)', hmac.new(APPKEY.encode(), c.encode(), hashlib.md5).hexdigest()),
            ('md5(c+appid)', md5(c + APPID)),
        ]
        for an, sign in cands:
            n += 1
            h = dict(base)
            h['sign'] = sign
            code, hs, data = conn.post(body, h)
            st = hs.get('result-status')
            memo = urllib.parse.unquote(hs.get('memo', ''))
            print('%-34s %-14s status=%-5s %s' % (name, an, st, memo))
            if st not in ('7002', '7003', '7014', None):
                print('MATCH content=%r sign=%s' % (c, sign))
                return
            if n > 120:
                print('stop')
                return


if __name__ == '__main__':
    main()
