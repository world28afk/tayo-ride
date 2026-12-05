import sys
import struct
sys.path.insert(0, 'tools')
import sg_unicorn as S


def u64(e, a):
    return struct.unpack('<Q', e.read(a, 8))[0]


def u32(e, a):
    return struct.unpack('<I', e.read(a, 4))[0]


def dump_map(e, base, label):
    print('=== %s @ %#x' % (label, base))
    arr = u64(e, base)
    cnt = u32(e, base + 8)
    print('  array %#x count %d' % (arr, cnt))
    for i in range(min(cnt, 8)):
        ent = u64(e, arr + i * 8)
        if not ent:
            continue
        mid = u32(e, ent)
        msub = u32(e, ent + 4)
        ft = u64(e, ent + 8)
        print('  module id=%d sub=%d funcTable=%#x' % (mid, msub, ft))
        if not ft:
            continue
        farr = u64(e, ft)
        fcnt = u32(e, ft + 8)
        for j in range(min(fcnt, 32)):
            f = u64(e, farr + j * 8)
            if not f:
                continue
            fid = u32(e, f)
            fsub = u32(e, f + 4)
            fob = u64(e, f + 8)
            st = u64(e, f + 0x10)
            print('    func id=%d sub=%d obf=%#x subTable=%#x' % (fid, fsub, fob, st))
            if not st:
                continue
            sarr = u64(e, st)
            scnt = u32(e, st + 8)
            for k in range(min(scnt, 8)):
                sub = u64(e, sarr + k * 8)
                if not sub:
                    continue
                sid = u32(e, sub)
                ssub = u32(e, sub + 4)
                s10 = u64(e, sub + 0x10)
                handler = (s10 ^ fob) & 0xFFFFFFFFFFFFFFFF
                print('      sub id=%d sub=%d [10]=%#x handler=%#x' % (sid, ssub, s10, handler))


def main():
    e = S.Emu()
    e.call(0x10491d4d0, x0=e.new_obj(9), x1=e.cstring('privateInitialize:'), x2=0)
    e.uc.ctl_flush_tb()
    dump_map(e, u64(e, 0x10e7aa420), 'map420')
    dump_map(e, u64(e, 0x10e7aa428), 'map428')


if __name__ == '__main__':
    main()
