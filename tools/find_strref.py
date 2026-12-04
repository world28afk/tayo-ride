import struct
import sys

sys.path.insert(0, 'tools')
import disas

TARGETS = ["/uac/auth/mobile/form", "/uac/auth/user/refreshToken", "/auth/oauth2/token"]

data = open(disas.BIN, 'rb').read()
TEXT_VM = 0x100000000
TEXT_SIZE = 0xc96c000

for target in TARGETS:
    raw = target.encode()
    idx = data.find(raw)
    if idx < 0 or idx > TEXT_SIZE:
        print(target, 'not found in text')
        continue
    vm = TEXT_VM + idx
    print(f'{target} at vm {vm:#x}')

    # scan for adrp/add pairs computing vm
    hits = []
    for off in range(0, TEXT_SIZE - 8, 4):
        w1 = struct.unpack_from('<I', data, off)[0]
        # ADRP
        if (w1 & 0x9F000000) != 0x90000000:
            continue
        rd = w1 & 0x1F
        immlo = (w1 >> 29) & 0x3
        immhi = (w1 >> 5) & 0x7FFFF
        imm = (immhi << 2) | immlo
        if imm & 0x100000:
            imm -= 0x200000
        page = (TEXT_VM + off) & ~0xFFF
        page += imm << 12
        # next instr ADD immediate
        w2 = struct.unpack_from('<I', data, off + 4)[0]
        if (w2 & 0xFF800000) != 0x91000000:
            continue
        rn = (w2 >> 5) & 0x1F
        if rn != rd:
            continue
        imm12 = (w2 >> 10) & 0xFFF
        if page + imm12 == vm:
            hits.append(TEXT_VM + off)

    print('  refs', len(hits), [hex(h) for h in hits[:6]])
    for h in hits[:2]:
        fn = disas.sym_at(h, tol=0x4000)
        print('   near symbol:', fn)
