import hashlib
import hmac

X = bytes.fromhex('bd6f9ca96b4e20149f9ff1175346ccf6')  # wb_decrypt(sign)
content = b'ts=Q91R9cK'

secrets = [
    'ALIPUBF8E25C4190939_IOS', 'ALIPUBF8E25C4190939', 'ALIPUBF8E25C4190939-dev',
    'ALIPUBF8E25C4190939_IOS-dev', 'com.tayo.msbox', 'dev', 'ZONTES', 'mPaaS',
    'aulkt2IFh3gDAHUeZdPCegeD', 'iPhone 17 Pro', '1.67', '197',
    'mpaas/ios/ALIPUBF8E25C4190939-dev', 'V_1.0', 'ONEX_CLOUD',
    '5.0.1', '1000', '', 'tayo', 'msbox',
]

hits = []


def add(label, b):
    if b == X:
        hits.append(label)


for s in secrets:
    k = s.encode()
    add('hmac_sha1(%r,c)[:16]' % s, hmac.new(k, content, hashlib.sha1).digest()[:16])
    add('hmac_md5(%r,c)' % s, hmac.new(k, content, hashlib.md5).digest())
    add('hmac_sha256(%r,c)[:16]' % s, hmac.new(k, content, hashlib.sha256).digest()[:16])
    add('md5(%r+c)' % s, hashlib.md5(k + content).digest())
    add('md5(c+%r)' % s, hashlib.md5(content + k).digest())
    add('sha1(%r+c)[:16]' % s, hashlib.sha1(k + content).digest()[:16])
    add('sha1(c+%r)[:16]' % s, hashlib.sha1(content + k).digest()[:16])
    add('hmac_sha1(c,%r)[:16]' % s, hmac.new(content, k, hashlib.sha1).digest()[:16])

print('hits', hits)
print('X', X.hex())
