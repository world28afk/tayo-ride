#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Fourth-stage probe (curl transport): try sign candidates derived from the
raw/encrypted body in case the gateway signs the wire body."""
import base64
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mgw_login_try as M

APPKEY = 'ALIPUBF8E25C4190939_IOS'
URL = 'https://mgw.mpaas.cn-hangzhou.aliyuncs.com/mgw.htm'


def md5(b):
    if isinstance(b, str):
        b = b.encode()
    return hashlib.md5(b).hexdigest()


def post_curl(body, headers):
    tmp = tempfile.mkdtemp(prefix='mgw_')
    bp = os.path.join(tmp, 'body.bin')
    hp = os.path.join(tmp, 'hdr.txt')
    open(bp, 'wb').write(body)
    with open(hp, 'w', encoding='utf-8') as f:
        for k, v in headers.items():
            if k.lower() == 'content-length':
                continue
            f.write('%s: %s\n' % (k, v))
    r = subprocess.run(['curl.exe', '-s', '-D', '-', '-o', os.path.join(tmp, 'resp.bin'),
                        '-X', 'POST', URL, '--data-binary', '@' + bp, '-H', '@' + hp,
                        '--max-time', '40'],
                       capture_output=True, text=True, encoding='utf-8', errors='replace')
    hdrs = {}
    for line in r.stdout.splitlines():
        if ':' in line:
            k, v = line.split(':', 1)
            hdrs[k.strip().lower()] = v.strip()
    data = b''
    rp = os.path.join(tmp, 'resp.bin')
    if os.path.exists(rp):
        data = open(rp, 'rb').read()
    return hdrs, data


def main():
    hdr, _ = M.load_capture()
    form = b'operationType=com.tayo.msbox.login&requestData=[]'
    body = M.envelope(os.urandom(16), form)
    ts = M.b62encode(int(time.time() * 1000))
    base = {k: v for k, v in hdr.items() if k.lower() != 'content-length'}
    base['ts'] = ts
    base.pop('sign', None)

    ct = body[4 + 512 + 4:]
    cands = [
        ('md5(ct+key)', md5(ct + APPKEY.encode())),
        ('md5(key+ct)', md5(APPKEY.encode() + ct)),
        ('md5(ct)', md5(ct)),
        ('md5(hexct+key)', md5(ct.hex() + APPKEY)),
        ('md5(b64ct+key)', md5(base64.b64encode(ct).decode() + APPKEY)),
        ('md5(body+key)', md5(body + APPKEY.encode())),
        ('md5(key+body)', md5(APPKEY.encode() + body)),
        ('md5(b64body+key)', md5(base64.b64encode(body).decode() + APPKEY)),
        ('md5(form+key)', md5(form + APPKEY.encode())),
        ('md5(key+form)', md5(APPKEY.encode() + form)),
        ('md5(form+&+key)', md5(form + b'&' + APPKEY.encode())),
        ('md5(ts+form+key)', md5(ts.encode() + form + APPKEY.encode())),
    ]
    for name, sign in cands:
        h = dict(base)
        h['sign'] = sign
        hs, data = post_curl(body, h)
        st = hs.get('result-status')
        memo = urllib.parse.unquote(hs.get('memo', ''))
        print('%-20s status=%-5s %s' % (name, st, memo))
        if st not in ('7002', '7003', '7014', None):
            print('MATCH', name, sign)
            return


if __name__ == '__main__':
    main()
