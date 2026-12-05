import os
import struct
import sys
import hashlib
import hmac
import base64

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sg_unicorn as S
import macho_binds as MB

TARGET = 'ebb920bed14526d9bfef31d062411ed9'
CONTENT = b'ts=Q91R9cK'
APPKEY = b'ALIPUBF8E25C4190939_IOS'


def main():
    e = S.Emu()
    p = e.alloc(open(os.path.join(MB.APPDIR, 'abs_1222.jpg'), 'rb').read())
    outs = e.alloc(bytes(8))
    e.call(0x103e1c610, x0=0x80002, x1=0, x2=outs, x3=p)
    sess = struct.unpack('<Q', e.read(outs, 8))[0]

    def wb(data):
        if len(data) % 16:
            return None
        inp = e.alloc(bytes(data))
        out = e.alloc(bytes(0x200))
        ol = e.alloc(struct.pack('<Q', 0x200))
        r = e.call(0x103e510c8, x0=sess + 0x45860, x1=inp, x2=len(data), x3=out, x4=0x200, x5=ol)
        if r != 0:
            return None
        n = struct.unpack('<Q', e.read(ol, 8))[0]
        return bytes(e.read(out, n))

    def md5(b):
        return hashlib.md5(b).hexdigest()

    def sha1(b):
        return hashlib.sha1(b).hexdigest()

    def h1(k, m):
        return hmac.new(k, m, hashlib.sha1).digest()

    def hm5(k, m):
        return hmac.new(k, m, hashlib.md5).hexdigest()

    results = []

    def check(label, val):
        if val == TARGET:
            print('*** MATCH', label)
            results.append(label)

    # build intermediate hashes
    h_app = h1(APPKEY, CONTENT)      # 20 bytes
    h_rev = h1(CONTENT, APPKEY)
    h_md5 = hashlib.md5(CONTENT).digest()
    h_sha = hashlib.sha1(CONTENT).digest()

    for name, h in [('hmac_sha1(a,c)', h_app), ('hmac_sha1(c,a)', h_rev), ('md5(c)', h_md5), ('sha1(c)', h_sha)]:
        for padname, padded in [('zero32', h.ljust(32, b'\0')[:32]), ('pkcs', h + bytes([16 - len(h) % 16]) * (16 - len(h) % 16))]:
            if len(padded) % 16:
                continue
            w = wb(padded)
            if w is None:
                continue
            check('wb(%s,%s) hex' % (name, padname), w.hex())
            check('md5(wb(%s,%s))' % (name, padname), md5(w))
            b64 = base64.b64encode(w)
            check('md5(b64(wb(%s,%s)))' % (name, padname), md5(b64))
            check('hmac_md5(a,b64(wb(%s,%s)))' % (name, padname), hm5(APPKEY, b64))
            check('sha1(b64(wb(%s,%s)))[:32]' % (name, padname), sha1(b64)[:32])
            check('hmac_sha1(a,b64(wb(%s,%s)))[:32]' % (name, padname), h1(APPKEY, b64).hex()[:32])
            check('hmac_sha1(a,wb(%s,%s))[:32]' % (name, padname), h1(APPKEY, w).hex()[:32])

    print('done, matches:', results)


if __name__ == '__main__':
    main()
