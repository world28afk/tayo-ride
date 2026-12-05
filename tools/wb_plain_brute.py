import hashlib
import hmac
import itertools
import base64

X = 'bd6f9ca96b4e20149f9ff1175346ccf6'  # whitebox_decrypt(target)
target = 'ebb920bed14526d9bfef31d062411ed9'
content = 'ts=Q91R9cK'
appkeys = ['ALIPUBF8E25C4190939_IOS', 'ALIPUBF8E25C4190939', 'ALIPUBF8E25C4190939-dev', '', 'mPaaS', 'ZONTES']
bodies = [content, 'Q91R9cK', content + '&', 'input=' + content, content + '\x00', content + '\n']

seen = set()
hits = []


def add(label, val):
    if isinstance(val, bytes):
        hx = val.hex()
    else:
        hx = val
    if hx in seen:
        return
    seen.add(hx)
    if hx == X:
        hits.append(label)
    # also first 16 / last 16
    if hx[:32] == X:
        hits.append(label + '[0:16]')
    if hx[-32:] == X:
        hits.append(label + '[-16:]')


for body in bodies:
    b = body.encode() if isinstance(body, str) else body
    for name in ('md5', 'sha1', 'sha256', 'sha512', 'blake2b', 'blake2s'):
        add('%s(%r)' % (name, body), hashlib.new(name, b).digest())
    for ak in appkeys:
        a = ak.encode()
        add('md5(%r+%r)' % (body, ak), hashlib.md5(b + a).digest())
        add('md5(%r+%r)' % (ak, body), hashlib.md5(a + b).digest())
        add('sha1(%r+%r)' % (body, ak), hashlib.sha1(b + a).digest())
        add('sha1(%r+%r)' % (ak, body), hashlib.sha1(a + b).digest())
        for name in ('md5', 'sha1', 'sha256'):
            try:
                add('hmac_%s(%r,%r)' % (name, ak, body), hmac.new(a, b, getattr(hashlib, name)).digest())
                add('hmac_%s(%r,%r)' % (name, body, ak), hmac.new(b, a, getattr(hashlib, name)).digest())
            except Exception:
                pass

print('hits', hits)
print('X', X)
print('target', target)
