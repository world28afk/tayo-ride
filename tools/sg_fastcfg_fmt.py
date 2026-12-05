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


def slice_ds(vm, length):
    fo = vm2off(vm)
    b = data[fo:fo + length]
    magic, a, b2, ln, namelen, x = struct.unpack_from('<IIHIHH', b, 0)
    jstart = 0x12 + namelen
    depth = 0
    end = None
    for i in range(jstart, len(b)):
        if b[i] == 0x7b:
            depth += 1
        elif b[i] == 0x7d:
            depth -= 1
            if depth == 0:
                end = i + 1
                break
    return b[:jstart], b[jstart:end], b[end:]


def run(label, fast, ba2):
    root = os.path.join(os.environ.get('TEMP', '/tmp'), 'tayo_sgroot_fmt')
    shutil.rmtree(root, ignore_errors=True)
    os.makedirs(root, exist_ok=True)
    for n in ('abs_1222.jpg', 'yw_1222.jpg'):
        src = os.path.join(MB.APPDIR, n)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(root, n))
    open(os.path.join(root, 'SG_FAST_CONFIG'), 'wb').write(fast)
    open(os.path.join(root, '.ba2f9c85'), 'wb').write(ba2)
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
    print('%-34s init=%s count=%s' % (label, r, cnt))


sh, sj, sb = slice_ds(0x10dc2f758, 0x7425)
th, tj, tb = slice_ds(0x10dc36de8, 0xd95a)
print('sig hdr/json/bin', len(sh), len(sj), len(sb))
print('stc hdr/json/bin', len(th), len(tj), len(tb))

run('sig-json/sig-bin', sj, sb)
run('sig-bin/sig-json', sb, sj)
run('stc-json/stc-bin', tj, tb)
run('stc-bin/stc-json', tb, tj)
run('sig-bin/sig-bin', sb, sb)
run('stc-bin/stc-bin', tb, tb)
