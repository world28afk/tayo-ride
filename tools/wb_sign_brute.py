import os
import struct
import sys
import hashlib
import hmac
import base64
import itertools

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sg_unicorn as S
import macho_binds as MB

TARGET = 'ebb920bed14526d9bfef31d062411ed9'
CONTENT = 'ts=Q91R9cK'
TS = 'Q91R9cK'


def wb(e, sess, data):
    inp = e.alloc(bytes(data))
    out = e.alloc(bytes(0x200))
    ol = e.alloc(struct.pack('<Q', 0x200))
    r = e.call(0x103e510c8, x0=sess + 0x45860, x1=inp, x2=len(data), x3=out, x4=0x200, x5=ol)
    if r != 0:
        return None
    n = struct.unpack('<Q', e.read(ol, 8))[0]
    return bytes(e.read(out, n))


def md5(b):
    return hashlib.md5(b).digest()


def sha1(b):
    return hashlib.sha1(b).digest()


def sha256(b):
    return hashlib.sha256(b).digest()


def hm(name, k, m):
    return hmac.new(k, m, getattr(hashlib, name)).digest()


def main():
    e = S.Emu()
    p = e.alloc(open(os.path.join(MB.APPDIR, 'abs_1222.jpg'), 'rb').read())
    outs = e.alloc(bytes(8))
    e.call(0x103e1c610, x0=0x80002, x1=0, x2=outs, x3=p)
    sess = struct.unpack('<Q', e.read(outs, 8))[0]
    print('session', hex(sess))

    appkeys = ['ALIPUBF8E25C4190939_IOS', 'ALIPUBF8E25C4190939', 'ALIPUBF8E25C4190939-dev', '', 'mPaaS']
    contents = [CONTENT, TS, 'ts=' + TS + '&', CONTENT + '&', 'input=' + CONTENT]

    def variants():
        seen = set()
        for c in contents:
            cb = c.encode()
            for ak in appkeys:
                ab = ak.encode()
                items = {
                    'md5(c)': md5(cb),
                    'md5(c+a)': md5(cb + ab),
                    'md5(a+c)': md5(ab + cb),
                    'sha1(c)[:16]': sha1(cb)[:16],
                    'sha1(c+a)[:16]': sha1(cb + ab)[:16],
                    'sha256(c)[:16]': sha256(cb)[:16],
                    'hmac_sha1(a,c)[:16]': hm('sha1', ab, cb)[:16],
                    'hmac_sha1(c,a)[:16]': hm('sha1', cb, ab)[:16],
                    'hmac_md5(a,c)': hm('md5', ab, cb),
                    'hmac_md5(c,a)': hm('md5', cb, ab),
                    'c16': cb.ljust(16, b'\0')[:16],
                    'c16r': cb.rjust(16, b'\0')[:16],
                }
                for k, v in items.items():
                    if v in seen:
                        continue
                    seen.add(v)
                    yield '%s|%s' % (k, ak), v
        # dedupe identical inputs
    for label, data in variants():
        out = wb(e, sess, data)
        if out is None:
            continue
        hx = out.hex()
        if hx[:32] == TARGET:
            print('*** MATCH wb(%s) = %s' % (label, hx))
        # also md5 of whitebox output
        if hashlib.md5(out).hexdigest() == TARGET:
            print('*** MATCH md5(wb(%s))' % label)
        # base64 then hash
        b64 = base64.b64encode(out)
        if hashlib.md5(b64).hexdigest() == TARGET:
            print('*** MATCH md5(b64(wb(%s)))' % label)
    print('done')


if __name__ == '__main__':
    main()
