#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""mgw login attempt for 升仕智行 (com.tayo.msbox) 1.67.

Everything below was reversed from the decrypted Mach-O; see
analysis/out/mgw_login_report.md for the addresses.

Wire format (POST https://mgw.mpaas.cn-hangzhou.aliyuncs.com/mgw.htm)
---------------------------------------------------------------------
body = envelope( RSA-4096-PKCS1(aes_key) , AES-128-CBC(aes_key, gzip(form)) )

    [0]        version        = 1                 (type 0/1; 2..7 for other types)
    [1..3]     u24be key_len  = 512               (RSA-4096 ciphertext)
    [4..]      rsa_key_blob   = RSA_PKCS1(16B aes key)
    [h+4]      cipher id      = 0x0b (0x0d when type==3)
    [h+5..h+7] u24be ct_len
    [h+8..]    aes_ct         = AES-128-CBC, IV=0, PKCS#7, plaintext = gzip(form)

form (plaintext, urlencoded):
    operationType=com.tayo.msbox.login&requestData=<json>&<common params>

Response: AES-128-CBC ciphertext (IV=0, PKCS#7), plaintext optionally gzip.
Decrypt it with the SAME aes_key you generated for the request.

Blocker: the `sign` header is produced by SecurityGuard
(-[SecurityGuardOpenSecureSignature signRequest:authCode:] ->
 callCoreSignFunctionsWithArray:appKey:signType:mask:), requestType 4,
over the sorted "k=v&..." param string + appKey.  It cannot be produced
off-device; pass a captured fresh sign with --sign.

Usage
-----
  python tools/mgw_login_try.py tsdecode
  python tools/mgw_login_try.py replay
  python tools/mgw_login_try.py forge                 # uses captured ts/sign (will be stale)
  python tools/mgw_login_try.py forge --sign <32hex> --ts now
"""
import argparse
import gzip
import hashlib
import io
import json
import os
import ssl
import sys
import time
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HAR = os.path.join(ROOT, 'refer', 'proxypin_export_2026-12-04(3).har')
ENTRY = 227
URL = 'https://mgw.mpaas.cn-hangzhou.aliyuncs.com/mgw.htm'
PEM = os.path.join(ROOT, 'analysis', 'out', 'mgw_pubkey.pem')

# +[DTRpcUtils ...] base table @0x10b4aa2a0
B64 = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/'


# --------------------------------------------------------------------------- #
def b64enc_int(n):
    out = []
    while True:
        out.append(B64[n & 0x3F])
        n >>= 6
        if n == 0:
            break
    return ''.join(reversed(out))


def b64dec_int(s):
    n = 0
    for ch in s:
        n = n * 64 + B64.index(ch)
    return n


# legacy aliases used by the probe scripts (alphabet is 0-9A-Za-z+/ , i.e. 64 chars)
b62encode = b64enc_int
b62decode = b64dec_int


def load_capture():
    d = json.load(io.open(HAR, encoding='utf-8'))
    e = d['log']['entries'][ENTRY]
    hdr = {}
    for h in e['request']['headers']:
        hdr[h['name']] = h['value']

    def tob(s):
        try:
            return s.encode('latin-1')
        except Exception:
            return s.encode('utf-8')

    return hdr, tob(e['request']['postData']['text'])


# --------------------------------------------------------------------------- #
def aes_cbc_encrypt(key, data, iv=b'\0' * 16):
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    pad = 16 - (len(data) % 16)
    data += bytes([pad]) * pad
    c = Cipher(algorithms.AES(key), modes.CBC(iv)).encryptor()
    return c.update(data) + c.finalize()


def aes_cbc_decrypt(key, data, iv=b'\0' * 16):
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    c = Cipher(algorithms.AES(key), modes.CBC(iv)).decryptor()
    out = c.update(data) + c.finalize()
    pad = out[-1]
    if 1 <= pad <= 16 and out[-pad:] == bytes([pad]) * pad:
        out = out[:-pad]
    return out


def rsa_encrypt(data):
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric import padding
    pub = serialization.load_pem_public_key(open(PEM, 'rb').read())
    return pub.encrypt(data, padding.PKCS1v15())


def envelope(key, plaintext):
    blob = rsa_encrypt(key)
    ct = aes_cbc_encrypt(key, gzip.compress(plaintext, 9))
    h = len(blob)
    out = bytearray([1]) + h.to_bytes(3, 'big') + blob + bytes([0x0b]) + len(ct).to_bytes(3, 'big') + ct
    return bytes(out)


# --------------------------------------------------------------------------- #
def post(body, headers):
    req = urllib.request.Request(URL, data=body, method='POST')
    for k, v in headers.items():
        if k.lower() == 'content-length':
            continue
        req.add_header(k, v)
    req.add_header('Content-Length', str(len(body)))
    ctx = ssl.create_default_context()
    last = None
    for _ in range(3):
        try:
            with urllib.request.urlopen(req, timeout=30, context=ctx) as r:
                return r.status, {k.lower(): v for k, v in r.headers.items()}, r.read()
        except urllib.error.HTTPError as e:
            return e.code, {k.lower(): v for k, v in e.headers.items()}, e.read()
        except Exception as e:
            last = e
            time.sleep(1)
    raise last


def dec_hdr(v):
    """Percent-decoded header value; http.client hands us latin-1 text, the
    gateway sends UTF-8 percent-encoding, so re-decode as UTF-8."""
    if not v:
        return ''
    s = urllib.parse.unquote(v)
    try:
        return s.encode('latin-1').decode('utf-8')
    except Exception:
        return s


def show(code, hs, data):
    try:
        sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    except Exception:
        pass
    memo = dec_hdr(hs.get('memo', ''))
    tips = dec_hdr(hs.get('tips', ''))
    print('HTTP %s  result-status=%s  bytes=%d' % (code, hs.get('result-status'), len(data)))
    if memo:
        print('  memo : %s' % memo)
    if tips:
        print('  tips : %s' % tips)
    if hs.get('mgw-traceid'):
        print('  trace: %s' % hs['mgw-traceid'])
    return hs.get('result-status')


# --------------------------------------------------------------------------- #
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('mode', choices=['tsdecode', 'replay', 'forge'])
    ap.add_argument('--ts', default=None, help="'now' or a base64-ish ts token")
    ap.add_argument('--sign', default=None)
    ap.add_argument('--account', default='17686931889')
    ap.add_argument('--password', default='qazxswqwe123.')
    ap.add_argument('--device-id', default='aulkt2IFh3gDAHUeZdPCegeD')
    ap.add_argument('--device-model', default='iPhone 17 Pro')
    ap.add_argument('--app-version', default='1.67')
    ap.add_argument('--brand', default='ZONTES')
    ap.add_argument('--minimal', action='store_true', help='send requestData=[] instead of the real login')
    args = ap.parse_args()

    hdr, cap_body = load_capture()

    if args.mode == 'tsdecode':
        for k in ('ts',):
            v = hdr[k]
            print('%s = %s -> %d (%s)' % (k, v, b64dec_int(v),
                                          time.strftime('%Y-%m-%d %H:%M:%SZ', time.gmtime(b64dec_int(v) / 1000))))
        print('server-time header of that capture: 1796393966544')
        return

    if args.mode == 'replay':
        print('== replay captured request (%d bytes)' % len(cap_body))
        show(*post(cap_body, hdr))
        return

    # ---- forge -----------------------------------------------------------
    key = os.urandom(16)
    if args.minimal:
        form = b'operationType=com.tayo.msbox.login&requestData=[]'
    else:
        devsign = '01:' + hashlib.md5((args.device_id + args.device_model + args.app_version).encode()).hexdigest()
        req = {'_requestBody': {
            'usercode': args.account, 'password': args.password,
            'grant_type': 'password', 'lang': 'CH', 'sys': 209,
            'brand': args.brand, 'deviceSign': devsign}}
        j = json.dumps([req], separators=(',', ':'))
        form = ('operationType=com.tayo.msbox.login&requestData=' +
                urllib.parse.quote(j, safe='')).encode()

    env = envelope(key, form)
    ts = args.ts
    if ts in (None, 'now'):
        ts = b64enc_int(int(time.time() * 1000))

    h = {k: v for k, v in hdr.items() if k.lower() != 'content-length'}
    h['ts'] = ts
    if args.sign:
        h['sign'] = args.sign
    else:
        h.setdefault('sign', hdr.get('sign'))

    print('== plaintext form (%d bytes)' % len(form))
    print('  ' + form.decode())
    print('== envelope %d bytes, aes_key=%s, ts=%s' % (len(env), key.hex(), ts))
    print('== sign=%s' % h.get('sign'))
    code, hs, data = post(env, h)
    st = show(code, hs, data)

    if st == '7003':
        print('>> gateway rejected the ts (stale). Supply a fresh --ts together with a matching --sign.')
    elif st == '7002':
        print('>> gateway rejected the signature (7002). The sign must be regenerated by SecurityGuard.')
    elif st == '7014':
        print('>> gateway reports empty sign data (7014).')
    elif data:
        try:
            pt = aes_cbc_decrypt(key, data)
            if pt[:2] == b'\x1f\x8b':
                pt = gzip.decompress(pt)
            print('== decrypted response ==')
            print(pt.decode('utf-8', 'replace'))
        except Exception as e:
            print('== decrypt failed: %r' % (e,))


if __name__ == '__main__':
    main()
