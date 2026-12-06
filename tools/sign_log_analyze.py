"""Analyse Documents/sign_capture.log from the injected dylib.

Usage:
    python tools/sign_log_analyze.py path/to/sign_capture.log

The log holds (content, sign) pairs produced by SecurityGuard on the device,
including fixed probes (e.g. content "ts=Q91R9cK" whose answer is
ebb920bed14526d9bfef31d062411ed9).  If the SG requestType-4 program is a plain
keyed hash over the content, one of the formulas below will match every pair.
"""

import base64
import hashlib
import hmac
import re
import sys

ENTRY = re.compile(r'^\[(algo|signKey|sg|probe)\](.*)$')
FIELD = re.compile(r'^\s{2,}(content|sign)=(.*)$')


def parse(path):
    pairs = []
    meta = {}
    cur = None
    for raw in open(path, 'r', encoding='utf-8', errors='replace'):
        line = raw.rstrip('\n')
        m = ENTRY.match(line)
        if m:
            if cur and 'content' in cur and 'sign' in cur:
                pairs.append(cur)
            cur = {'tag': m.group(1)}
            head = m.group(2)
            for k in ('type', 'key', 'autoCode'):
                mm = re.search(r'%s=(\S+)' % k, head)
                if mm:
                    cur[k] = mm.group(1)
            continue
        m = FIELD.match(line)
        if m and cur is not None:
            cur[m.group(1)] = m.group(2)
    if cur and 'content' in cur and 'sign' in cur:
        pairs.append(cur)
    return pairs


def variants(key, autocode, content):
    k = key or ''
    a = autocode or ''
    c = content or ''
    out = {
        'plain': c,
        'k+c': k + c,
        'c+k': c + k,
        'k+c+k': k + c + k,
        'k+c+a': k + c + a,
        'k+a+c': k + a + c,
        'c+k+a': c + k + a,
        'a+k+c': a + k + c,
        'c+a+k': c + a + k,
        'k&c': k + '&' + c,
        'c&k': c + '&' + k,
        'k=c': k + '=' + c,
    }
    if '_' in k:
        base = k.split('_')[0]
        out['base+c'] = base + c
        out['c+base'] = c + base
    return out


def digest(algo, data):
    return hashlib.new(algo, data.encode()).hexdigest()


def hmacd(algo, key, data):
    return hmac.new(key.encode(), data.encode(), getattr(hashlib, algo)).hexdigest()


def main():
    path = sys.argv[1]
    pairs = parse(path)
    if not pairs:
        print('no (content, sign) pairs found')
        return
    print('pairs: %d' % len(pairs))
    for p in pairs:
        print('  [%s] content=%r sign=%s' % (p.get('tag'), p.get('content'), p.get('sign')))

    real = [p for p in pairs if p.get('tag') == 'probe'] or pairs
    key = next((p.get('key') for p in pairs if p.get('key')), '')
    autocode = next((p.get('autoCode') for p in pairs if p.get('autoCode')), '')
    print('\nkey=%r autoCode=%r  testing %d pairs' % (key, autocode, len(real)))

    algos = ('md5', 'sha1', 'sha256')
    winners = []
    for algo in algos:
        for vname in variants(key, autocode, ''):
            for mode in ('digest', 'hmac'):
                ok = True
                for p in real:
                    v = variants(key, autocode, p['content'])[vname]
                    h = digest(algo, v) if mode == 'digest' else hmacd(algo, key, v)
                    if h[:len(p['sign'])] != p['sign'].lower():
                        ok = False
                        break
                if ok:
                    winners.append((algo, mode, vname))
    if winners:
        print('\nMATCH:', winners)
    else:
        print('\nno simple hash formula matched')

    # does the sign depend on the content at all?
    signs = {p['sign'] for p in real}
    print('\ndistinct signs: %d / %d (content-sensitive: %s)'
          % (len(signs), len(real), 'yes' if len(signs) > 1 else 'NO'))
    for p in real:
        print('  len(content)=%-5d sign=%s' % (len(p.get('content') or ''), p.get('sign')))


if __name__ == '__main__':
    main()
