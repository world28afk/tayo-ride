import hashlib
import hmac
import itertools

target = 'ebb920bed14526d9bfef31d062411ed9'
content = 'ts=Q91R9cK'
ts = 'Q91R9cK'
appkeys = ['ALIPUBF8E25C4190939_IOS', 'ALIPUBF8E25C4190939', 'ALIPUBF8E25C4190939_IOS',
           'ALIPUBF8E25C4190939-dev', 'dev', '', 'mPaaS']
bodies = [content, ts, 'ts=' + ts, content + '&', 'input=' + content,
          'operationType=com.tayo.msbox.login&' + content,
          'requestType=4&' + content]


def h(name, data):
    return hashlib.new(name, data).hexdigest()


def hm(name, key, data):
    return hmac.new(key, data, getattr(hashlib, name)).hexdigest()


found = []
for body in bodies:
    b = body.encode()
    for name in ('md5', 'sha1', 'sha256', 'sha512'):
        d = h(name, b)
        if d[:32] == target or d[-32:] == target:
            found.append((name, 'plain', body))
    for key in appkeys:
        k = key.encode()
        for name in ('md5', 'sha1', 'sha256'):
            try:
                d = hm(name, k, b)
            except Exception:
                continue
            if d[:32] == target or d[-32:] == target:
                found.append((name, 'hmac', key, body))
    # md5 of hash chains
    for name in ('md5', 'sha1', 'sha256'):
        d = h(name, b)
        if h('md5', d.encode()) == target:
            found.append(('md5(%s)' % name, body))

print('found', found)
# Also print md5 of content for reference
print('md5(content)', h('md5', content.encode()))
print('md5(ts)', h('md5', ts.encode()))
print('sha1(content)[:32]', h('sha1', content.encode())[:32])
