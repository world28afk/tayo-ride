#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Reproduce the decisive gateway experiments and write a log.

A. exact replay of the captured request (ts stale)        -> 7003
B. forged envelope (our RSA/AES key) + captured ts/sign   -> 7003
C. forged envelope + fresh ts + captured sign             -> 7002
D. forged envelope + fresh ts + no sign header            -> 7014
E. forged envelope (new body) + captured headers          -> 7003

Transport is curl.exe because the gateway intermittently drops Python's TLS
handshake (SSLEOFError) while curl is accepted.
"""
import os
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mgw_login_try as M

OUT = os.path.join(M.ROOT, 'analysis', 'out', 'mgw_probe_results.txt')
URL = 'https://mgw.mpaas.cn-hangzhou.aliyuncs.com/mgw.htm'


def post_curl(body, headers, tries=5):
    tmp = tempfile.mkdtemp(prefix='mgw_')
    bp = os.path.join(tmp, 'body.bin')
    hp = os.path.join(tmp, 'hdr.txt')
    rp = os.path.join(tmp, 'resp.bin')
    open(bp, 'wb').write(body)
    with open(hp, 'w', encoding='utf-8') as f:
        for k, v in headers.items():
            if k.lower() == 'content-length':
                continue
            f.write('%s: %s\n' % (k, v))
    last = ({}, b'')
    for _ in range(tries):
        if os.path.exists(rp):
            os.remove(rp)
        r = subprocess.run(['curl.exe', '-s', '-D', '-', '-o', rp, '-X', 'POST', URL,
                            '--data-binary', '@' + bp, '-H', '@' + hp, '--max-time', '40'],
                           capture_output=True, text=True, encoding='utf-8', errors='replace')
        hs = {}
        for line in r.stdout.splitlines():
            if ':' in line:
                k, v = line.split(':', 1)
                hs[k.strip().lower()] = v.strip()
        data = open(rp, 'rb').read() if os.path.exists(rp) else b''
        if 'result-status' in hs:
            return hs, data
        last = (hs, data)
        time.sleep(1.0)
    return last


def main():
    hdr, cap = M.load_capture()
    with open(OUT, 'w', encoding='utf-8', newline='\n') as f:
        def log(s):
            print(s)
            f.write(s + '\n')

        ts_cap, sign_cap = hdr['ts'], hdr['sign']
        log('# mgw gateway probe results  %s' % time.strftime('%Y-%m-%d %H:%M:%SZ', time.gmtime()))
        log('capture ts=%s -> %d (%s), sign=%s' % (
            ts_cap, M.b64dec_int(ts_cap),
            time.strftime('%Y-%m-%d %H:%M:%SZ', time.gmtime(M.b64dec_int(ts_cap) / 1000)), sign_cap))
        log('now ts=%s -> %d' % (M.b64enc_int(int(time.time() * 1000)), int(time.time() * 1000)))

        def run(tag, body, headers, note=''):
            hs, data = post_curl(body, headers)
            memo = M.dec_hdr(hs.get('memo', ''))
            tips = M.dec_hdr(hs.get('tips', ''))
            log('%-4s HTTP=%s result-status=%-5s memo=%r tips=%r resp-bytes=%d %s' % (
                tag, hs.get('http/1.1', '200').split()[0] if hs.get('http/1.1') else '200',
                hs.get('result-status'), memo, tips, len(data), note))
            return hs

        run('A', cap, hdr, '(replay captured request)')
        form = b'operationType=com.tayo.msbox.login&requestData=[]'
        bodyB = M.envelope(os.urandom(16), form)
        hB = {k: v for k, v in hdr.items() if k.lower() != 'content-length'}
        log('B envelope %d bytes' % len(bodyB))
        run('B', bodyB, hB, '(our envelope + captured ts/sign)')
        fresh = M.b64enc_int(int(time.time() * 1000))
        hC = dict(hB)
        hC['ts'] = fresh
        run('C', bodyB, hC, '(fresh ts + captured sign)')
        hD = dict(hC)
        hD.pop('sign', None)
        run('D', bodyB, hD, '(fresh ts, no sign)')
        run('E', M.envelope(os.urandom(16), form), hB, '(new body + captured headers)')


if __name__ == '__main__':
    main()
