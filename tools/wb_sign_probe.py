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
CONTENT = 'ts=Q91R9cK'
APPKEY = 'ALIPUBF8E25C4190939_IOS'


def wb(e, sess, data):
    inp = e.alloc(bytes(data))
    out = e.alloc(bytes(0x100))
    ol = e.alloc(struct.pack('<Q', 0x100))
    r = e.call(0x103e510c8, x0=sess + 0x45860, x1=inp, x2=len(data), x3=out, x4=0x100, x5=ol)
    if r != 0:
        return None
    n = struct.unpack('<Q', e.read(ol, 8))[0]
    return bytes(e.read(out, n))


def make_session(e, name):
    p = e.alloc(open(os.path.join(MB.APPDIR, name), 'rb').read())
    outs = e.alloc(bytes(8))
    e.call(0x103e1c610, x0=0x80002, x1=0, x2=outs, x3=p)
    return struct.unpack('<Q', e.read(outs, 8))[0]


def md5(b):
    return hashlib.md5(b).digest()


def sha1(b):
    return hashlib.sha1(b).digest()


def hmac_sha1(k, m):
    return hmac.new(k, m, hashlib.sha1).digest()


def main():
    e = S.Emu()
    c = CONTENT.encode()
    a = APPKEY.encode()

    inputs = {
        'content16': c.ljust(16, b'\0')[:16],
        'md5(content)': md5(c),
        'sha1(content)[:16]': sha1(c)[:16],
        'hmac_sha1(appkey,content)[:16]': hmac_sha1(a, c)[:16],
        'hmac_sha1(content,appkey)[:16]': hmac_sha1(c, a)[:16],
        'hmac_sha1(appkey,content)full': hmac_sha1(a, c),
        'md5(content+appkey)': md5(c + a),
        'md5(appkey+content)': md5(a + c),
    }

    for keyname in ('abs_1222.jpg', 'yw_1222.jpg'):
        sess = make_session(e, keyname)
        if not sess:
            print(keyname, 'no session')
            continue
        print('===', keyname, hex(sess))
        for label, data in inputs.items():
            out = wb(e, sess, data)
            if out is None:
                print('  %-32s FAIL' % label)
                continue
            hx = out.hex()
            mark = ' <== TARGET' if hx[:32] == TARGET or hx[-32:] == TARGET else ''
            print('  %-32s %s%s' % (label, hx[:64], mark))


if __name__ == '__main__':
    main()
