import os
import sys
import struct
import hashlib
import hmac

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sg_unicorn as S
import macho_binds as MB
import mgw_login_try as M
from mgw_sign_oracle import build_form, build_content, APPKEY

TARGET = 'ebb920bed14526d9bfef31d062411ed9'


def main():
    account = '17686931889'
    password = 'qazxswqwe123.'
    device_id = 'a u l k t 2 I F h 3 g D A H U e Z d P C e g e D'.replace(' ', '')
    device_model = 'iPhone 17 Pro'
    app_version = '1.67'

    hdr, _ = M.load_capture()
    form, j = build_form(account, password, device_id, device_model, app_version)
    form_pairs = [('operationType', 'com.tayo.msbox.login'), ('requestData', j)]
    content = build_content(hdr, form_pairs)
    print('content len', len(content))
    print(content[:160])
    cb = content.encode()

    e = S.Emu()
    p = e.alloc(open(os.path.join(MB.APPDIR, 'abs_1222.jpg'), 'rb').read())
    outs = e.alloc(bytes(8))
    e.call(0x103e1c610, x0=0x80002, x1=0, x2=outs, x3=p)
    sess = struct.unpack('<Q', e.read(outs, 8))[0]

    def wb(data):
        if len(data) % 16 or not data:
            return None
        inp = e.alloc(bytes(data))
        out = e.alloc(bytes(0x400))
        ol = e.alloc(struct.pack('<Q', 0x400))
        r = e.call(0x103e510c8, x0=sess + 0x45860, x1=inp, x2=len(data), x3=out, x4=0x400, x5=ol)
        if r != 0:
            return None
        n = struct.unpack('<Q', e.read(ol, 8))[0]
        return bytes(e.read(out, n))

    a = APPKEY.encode()
    cands = {
        'md5(content)': hashlib.md5(cb).digest(),
        'sha1(content)[:16]': hashlib.sha1(cb).digest()[:16],
        'sha256(content)[:16]': hashlib.sha256(cb).digest()[:16],
        'hmac_sha1(a,c)[:16]': hmac.new(a, cb, hashlib.sha1).digest()[:16],
        'hmac_md5(a,c)': hmac.new(a, cb, hashlib.md5).digest(),
        'md5(c+a)': hashlib.md5(cb + a).digest(),
        'md5(a+c)': hashlib.md5(a + cb).digest(),
    }
    for label, data in cands.items():
        w = wb(data)
        if w is None:
            print(label, 'FAIL')
            continue
        hx = w.hex()
        mark = ' <== MATCH' if hx[:32] == TARGET else ''
        print('%-24s %s%s' % (label, hx[:64], mark))


if __name__ == '__main__':
    main()
