#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Try simple-hash sign candidates over the EXACT content the app signs.

The earlier probes used a dummy form and hashed the ciphertext.  This one
reconstructs the real `content` = sorted(k=v&...) over the headers + form
params (requestData raw JSON, not url-encoded), then tests a batch of
candidate algorithms against the gateway oracle (7002 = bad sign).
"""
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


def build_form(account, password, device_id, device_model, app_version, brand='ZONTES'):
    devsign = '01:' + hashlib.md5((device_id + device_model + app_version).encode()).hexdigest()
    req = {'_requestBody': {
        'usercode': account, 'password': password,
        'grant_type': 'password', 'lang': 'CH', 'sys': 209,
        'brand': brand, 'deviceSign': devsign}}
    j = json.dumps([req], separators=(',', ':'))
    return 'operationType=com.tayo.msbox.login&requestData=' + urllib.parse.quote(j, safe=''), j


def build_content(headers, form_pairs):
    """sorted k=v&... ; headers first then form; exclude sign/content-length."""
    d = {}
    for k, v in headers.items():
        lk = k.lower()
        if lk in ('sign', 'content-length'):
            continue
        d[lk] = v
    for k, v in form_pairs:
        d[k] = v
    keys = sorted(d.keys())
    return '&'.join('%s=%s' % (k, d[k]) for k in keys)


def md5(b):
    return hashlib.md5(b if isinstance(b, bytes) else b.encode()).hexdigest()


def sha1_16(b):
    return hashlib.sha1(b if isinstance(b, bytes) else b.encode()).hexdigest()[:32]


def candidates(content, appkey):
    c = content
    a = appkey
    out = []
    out.append(('md5(c+a)', md5(c + a)))
    out.append(('md5(a+c)', md5(a + c)))
    out.append(('md5(c)', md5(c)))
    out.append(('md5(c+&+a)', md5(c + '&' + a)))
    out.append(('md5(a+&+c)', md5(a + '&' + c)))
    out.append(('md5(c+_IOS)', md5(c + '_IOS')))
    out.append(('hmac_md5(a,c)', hmac.new(a.encode(), c.encode(), hashlib.md5).hexdigest()))
    out.append(('hmac_md5(c,a)', hmac.new(c.encode(), a.encode(), hashlib.md5).hexdigest()))
    out.append(('hmac_sha1(a,c)16', hmac.new(a.encode(), c.encode(), hashlib.sha1).hexdigest()[:32]))
    out.append(('sha1(c+a)16', sha1_16(c + a)))
    out.append(('sha1(a+c)16', sha1_16(a + c)))
    out.append(('md5(c.upper()+a)', md5(c.upper() + a)))
    out.append(('md5(a+c.upper())', md5(a + c.upper())))
    out.append(('md5(c+a).upper', md5(c + a).upper()))
    return out


def main():
    account = '17686931889'
    password = 'qazxswqwe123.'
    device_id = 'aulkt2IFh3gDAHUeZdPCegeD'
    device_model = 'iPhone 17 Pro'
    app_version = '1.67'

    hdr, _ = M.load_capture()
    form, j = build_form(account, password, device_id, device_model, app_version)
    form_pairs = [('operationType', 'com.tayo.msbox.login'), ('requestData', j)]

    key = os.urandom(16)
    env = M.envelope(key, form.encode())
    ts = M.b64enc_int(int(time.time() * 1000))

    base = {k: v for k, v in hdr.items() if k.lower() != 'content-length'}
    base['ts'] = ts
    base.pop('sign', None)

    content = build_content(base, form_pairs)
    print('content (%d bytes):' % len(content))
    print('  ' + content[:300])
    print('ts', ts)
    print()

    for name, sign in candidates(content, APPKEY):
        h = dict(base)
        h['sign'] = sign
        code, hs, data = M.post(env, h)
        st = hs.get('result-status')
        memo = M.dec_hdr(hs.get('memo', ''))
        print('%-22s status=%-5s %s' % (name, st, memo[:60]))
        if st not in ('7002', '7003', '7014', None):
            print('*** MATCH', name, sign)
            return
        # fresh key/env each attempt would be needed if the server binds body to sign;
        # but sign covers params only, so reuse is fine.
    print('no match')


if __name__ == '__main__':
    main()
