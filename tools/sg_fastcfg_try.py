import os
import sys
import struct
import shutil
sys.path.insert(0, 'tools')
import sg_unicorn as S
import macho_binds as MB

data = open(MB.BIN, 'rb').read()


def vm2off(a):
    for name, vm, vsize, off, fsize, sects in MB.SEGS:
        if vm <= a < vm + vsize:
            return off + (a - vm)
    return None


def datastore_bytes(vm, length):
    fo = vm2off(vm)
    return data[fo:fo + length]


def run(label, fast, ba2):
    root = os.path.join(os.environ.get('TEMP', '/tmp'), 'tayo_sgroot_test')
    shutil.rmtree(root, ignore_errors=True)
    os.makedirs(root, exist_ok=True)
    for n in ('abs_1222.jpg', 'yw_1222.jpg'):
        src = os.path.join(MB.APPDIR, n)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(root, n))
    with open(os.path.join(root, 'SG_FAST_CONFIG'), 'wb') as f:
        f.write(fast)
    with open(os.path.join(root, '.ba2f9c85'), 'wb') as f:
        f.write(ba2)
    e = S.Emu()
    orig = e.msg_send

    def msg(recv, sel_addr, args):
        if e.cstr(sel_addr) == 'getSgRootPath':
            return e.new_string(root)
        return orig(recv, sel_addr, args)
    e.msg_send = msg
    r = e.call(0x10491d4d0, x0=e.new_obj(9), x1=e.cstring('privateInitialize:'), x2=0)
    g = struct.unpack('<Q', e.read(0x10e7a6a48, 8))[0]
    cnt = struct.unpack('<I', e.read(g + 8, 4))[0] if g else -1
    print('%-28s init=%s global=%s count=%s' % (label, r, hex(g) if g else g, cnt))
    return cnt


sig = datastore_bytes(0x10dc2f758, 0x7425)
stc = datastore_bytes(0x10dc36de8, 0xd95a)
print('sig bytes', len(sig), 'stc bytes', len(stc))

run('empty/empty', b'', b'')
run('sig/sig', sig, sig)
run('stc/stc', stc, stc)
run('sig/stc', sig, stc)
run('stc/sig', stc, sig)
