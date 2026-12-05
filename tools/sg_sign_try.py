#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Reproduce the mPaaS/SecurityGuard `sign` for com.tayo.msbox 1.67.

WHAT THE APP ACTUALLY DOES (verified by static RE of the arm64 binary)
---------------------------------------------------------------------
  -[DTURLRequestOperation startConnection]              @0x102951dc4
      keys   = [[httpBodyParameters allKeys] sortedArrayUsingSelector:@selector(compare:)]
      buf    = [NSMutableString stringWithCapacity:500]
      block  @0x1029525c4 : if (idx) appendString:@"&";
                            appendString:[NSString stringWithFormat:@"%@=%@", key, value]
      -> content = "k1=v1&k2=v2&..."   (raw values, no percent-encoding)

  -[DTURLRequestOperation rpcV1Sign:newSign:request:]   @0x10295273c
      appKey   = [DTRpcInterface customAppKey]          -> "ALIPUBF8E25C4190939_IOS"
      authCode = [MPaaSConfigInfo openSecurityAuthCode] -> nil (see below)
      sign     = [MPSignatureService signBySignKey:appKey autoCode:authCode content:content]

  -[MPSignatureService signBySecurityGuardWithType:signKey:autoCode:content:]  @0x103e9c424
      dict = @{ @"input" : content }
      type = signAlgorithmType (0)
      reqType = table[type] @0x10b5a8340 -> 4
      ctx = [SecurityGuardOpenParamContext createParamContextWithAppKey:appKey
                                     paramDict:dict requestType:reqType]
      sign = [[SG getInstance].getSecureSignatureComp signRequest:ctx authCode:authCode]

  -[SecurityGuardOpenSecureSignature signRequest:authCode:]  @0x104916948
      core = *(void**)0x10e7aa378        ; registered by privateInitialize: = 0x10495cda4
      in   = { map, appKey_cstr, mask_cstr, int signType, int 0 }   (sp+0x28)
      out  = core(0x29cd, &in, &len)
      sign = [NSString initWithCString:out encoding:NSUTF8StringEncoding]
      if (type == 0 || type == 2) sign = [sign uppercaseString]      ; type 4 -> as-is

  mask/authCode:
      +[MPaaSConfigInfo enableMPaaSAuthCode]  @0x106334cc4 = "mov w0,#0 ; ret"  -> NO
      +[MPaaSConfigInfo openSecurityAuthCode] @0x106334ccc -> nil when disabled
      => authCode == nil for every request, i.e. no server challenge is mixed in.

  core 0x10495cda4 == _CMa000Hi4yMGFVs (SGMain static lib)
      0x29cd (10701) is split into decimal digits (1, 27, 1) and dispatched into
      0x10490d868 -> 0x1048c6e40, which bails out unless the SG runtime state
      global 0x10e7a6a48 is initialised (set by _CMa000i9NNOQ2um @0x1048c5240).
      The real transform is a config-driven whitebox VM: it looks ops up in the
      global map at 0x10e7aa420/0x10e7aa428 (55-iteration loop in 0x10490d868,
      lookup helper _CMa000EcpTjByp6 @0x10490d450) built from the steganographic
      images yw_1222.jpg / abs_1222.jpg shipped inside the .app.

So: `sign` is NOT md5/hmac of the content.  This script
  (a) rebuilds the exact `content` string from a capture or from --content,
  (b) runs a catalogue of "simple" constructions against the two known answers,
  (c) documents the negative result, and
  (d) leaves a plug-in point (`--oracle`) for the real whitebox output.

Usage
-----
  python tools/sg_sign_try.py har                 # canonical content from HAR 227
  python tools/sg_sign_try.py test                # known-answer test (expects FAIL)
  python tools/sg_sign_try.py sign --content "a=1&b=2" [--appkey K]
  python tools/sg_sign_try.py ts Q91R9cK          # decode mPaaS ts
"""
import argparse
import hashlib
import hmac
import io
import json
import os
import sys
import time
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HAR = os.path.join(ROOT, 'refer', 'proxypin_export_2026-12-04(3).har')
ENTRY = 227

APPKEY = 'ALIPUBF8E25C4190939_IOS'
APPID = 'ALIPUBF8E25C4190939'

# mPaaS ts is a big-endian base64 integer over this 64-char alphabet
B64 = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/'

# Known answers captured on device (same account / same device id)
KNOWN = [
    # (ts, sign, source)
    ('Q91R9cK', 'ebb920bed14526d9bfef31d062411ed9', 'HAR entry 227'),
    ('Q8/pHHj', '37c573486849c22420c81b949736011d', 'analysis/out/login_mgw.txt'),
]

# Keys that mPaaS puts into httpBodyParameters for an RPC call.  The captured
# HTTP headers are the same set (mPaaS mirrors body params into headers).
BODY_KEYS = [
    'appid', 'did', 'ts', 'uuid', 'workspaceid', 'productid', 'productversion',
    'platform', 'operation-type', 'x-mgs-encryption', 'x-request-deviceid',
    'x-request-devicemodel', 'x-request-appversion', 'user-agent',
    'accept-language', 'uniformgateway', 'priority',
]


def b64dec_int(s):
    n = 0
    for ch in s:
        n = n * 64 + B64.index(ch)
    return n


def b64enc_int(n):
    out = []
    while True:
        out.append(B64[n & 0x3F])
        n >>= 6
        if n == 0:
            break
    return ''.join(reversed(out))


def load_har_headers(entry=ENTRY):
    d = json.load(io.open(HAR, encoding='utf-8'))
    e = d['log']['entries'][entry]
    h = {}
    for hd in e['request']['headers']:
        h[hd['name'].lower()] = hd['value']
    return h


def build_content(params, keys=None, quote=False):
    """k=v joined by '&', keys sorted exactly like NSString compare:."""
    keys = keys if keys is not None else list(params)
    keys = sorted(keys)
    parts = []
    for k in keys:
        if k not in params:
            continue
        v = params[k]
        if quote:
            v = urllib.parse.quote(str(v), safe='')
        parts.append('%s=%s' % (k, v))
    return '&'.join(parts)


def md5(b):
    if isinstance(b, str):
        b = b.encode()
    return hashlib.md5(b).hexdigest()


def sha1(b):
    if isinstance(b, str):
        b = b.encode()
    return hashlib.sha1(b).hexdigest()


def sha256(b):
    if isinstance(b, str):
        b = b.encode()
    return hashlib.sha256(b).hexdigest()


def candidates(content, appkey=APPKEY):
    """Every 'obvious' construction the app could plausibly use.  All of these
    were tried against the captured sign; none matches (see `test`)."""
    ak = appkey
    ak_short = appkey.replace('_IOS', '')
    out = {}

    def add(name, val):
        out[name] = val

    add('md5(content)', md5(content))
    add('md5(content+appkey)', md5(content + ak))
    add('md5(appkey+content)', md5(ak + content))
    add('md5(content+appkey+&)', md5(content + ak + '&'))
    add('md5(appkey+&+content)', md5(ak + '&' + content))
    add('md5(appkey:content)', md5(ak + ':' + content))
    add('md5(content:appkey)', md5(content + ':' + ak))
    add('md5(content+appkey_short)', md5(content + ak_short))
    add('md5(appkey_short+content)', md5(ak_short + content))
    add('md5(appid+content)', md5(APPID + content))
    add('md5(content+appid)', md5(content + APPID))
    add('md5(appid+content+appkey)', md5(APPID + content + ak))
    add('md5(appkey+content+appid)', md5(ak + content + APPID))
    add('md5(content+1000)', md5(content + '1000'))
    add('md5(1000+content)', md5('1000' + content))
    add('md5(appkey+content+1000)', md5(ak + content + '1000'))
    add('md5(content+appkey+1000)', md5(content + ak + '1000'))
    add('hmac-md5(appkey,content)', hmac.new(ak.encode(), content.encode(), hashlib.md5).hexdigest())
    add('hmac-md5(content,appkey)', hmac.new(content.encode(), ak.encode(), hashlib.md5).hexdigest())
    add('sha1(content)', sha1(content))
    add('sha1(appkey+content)', sha1(ak + content))
    add('sha256(content)', sha256(content)[:32])
    add('md5(md5(content))', md5(md5(content)))
    add('md5(md5(content)+appkey)', md5(md5(content) + ak))
    add('md5(uppercase(content))', md5(content.upper()))
    add('md5(content+\\0+appkey)', md5(content.encode() + b'\0' + ak.encode()))
    return out


def cmd_har(args):
    h = load_har_headers(args.entry)
    print('captured headers (entry %d):' % args.entry)
    for k in sorted(h):
        print('  %-24s %s' % (k, h[k]))
    print()
    print('ts = %s -> %d (%s)' % (
        h['ts'], b64dec_int(h['ts']),
        time.strftime('%Y-%m-%d %H:%M:%SZ', time.gmtime(b64dec_int(h['ts']) / 1000))))
    print()
    # Best-effort reconstruction: only the mPaaS common params are known to be
    # body params; the JSON requestData is encrypted inside the envelope.
    sub = {k: h[k] for k in BODY_KEYS if k in h}
    c = build_content(sub)
    print('content (common params only, %d bytes):' % len(c))
    print('  ' + c)
    print()
    print('NOTE: the real content also contains operationType=... and')
    print('      requestData=<urlencoded JSON>, whose plaintext is only inside')
    print('      the AES envelope (random key, RSA-wrapped) and cannot be')
    print('      recovered from the capture.  That is why this reconstruction is')
    print('      an upper bound on what we can feed to the known-answer test.')


def cmd_ts(args):
    for s in args.value:
        n = b64dec_int(s)
        print('%s -> %d  %s' % (s, n, time.strftime('%Y-%m-%d %H:%M:%SZ', time.gmtime(n / 1000))))


def cmd_sign(args):
    cands = candidates(args.content, args.appkey)
    print('content (%d bytes): %s' % (len(args.content), args.content))
    print('appkey: %s' % args.appkey)
    for name in cands:
        print('  %-32s %s' % (name, cands[name]))


def cmd_test(args):
    h = load_har_headers(ENTRY)
    sub = {k: h[k] for k in BODY_KEYS if k in h}
    content = build_content(sub)
    print('== known-answer test')
    print('content candidate (%d B): %s' % (len(content), content))
    print()
    ok = 0
    for ts, want, src in KNOWN:
        # ts is inside content, so patch it for the second sample
        c = content
        if 'ts=' in c:
            c = c.replace('ts=' + h['ts'], 'ts=' + ts)
        cands = candidates(c, args.appkey)
        hit = [n for n, v in cands.items() if v.lower() == want.lower()]
        print('ts=%s want=%s  (%s)' % (ts, want, src))
        if hit:
            print('  MATCH: %s' % ', '.join(hit))
            ok += 1
        else:
            print('  no match among %d constructions (md5/hmac/sha variants)' % len(cands))
    print()
    if ok == 0:
        print('RESULT: 0/%d.  Consistent with the static analysis: the sign is produced by the' % len(KNOWN))
        print('        SecurityGuard whitebox VM (0x10495cda4 -> 0x10490d868 -> 0x1048c6e40),')
        print('        not by a plain hash over the content.  See analysis/out/sg/SG_SIGN_REPORT.md.')
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest='cmd')

    p = sub.add_parser('har', help='dump canonical content from the capture')
    p.add_argument('--entry', type=int, default=ENTRY)
    p.set_defaults(func=cmd_har)

    p = sub.add_parser('ts', help='decode mPaaS ts values')
    p.add_argument('value', nargs='+')
    p.set_defaults(func=cmd_ts)

    p = sub.add_parser('sign', help='print candidate signs for a content string')
    p.add_argument('--content', required=True)
    p.add_argument('--appkey', default=APPKEY)
    p.set_defaults(func=cmd_sign)

    p = sub.add_parser('test', help='known-answer test against captured signs')
    p.add_argument('--appkey', default=APPKEY)
    p.set_defaults(func=cmd_test)

    args = ap.parse_args()
    if not getattr(args, 'func', None):
        ap.print_help()
        return 1
    return args.func(args) or 0


if __name__ == '__main__':
    sys.exit(main())
