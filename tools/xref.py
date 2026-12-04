import struct, sys
from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM

BIN = r'analysis/tayo/Payload/升仕智能.app/升仕智能'
TEXT_VM = 0x100000000
TEXT_SIZE = 0xc96c000
f = open(BIN, 'rb')

syms = []
for line in open('analysis/out/symbols.tsv', encoding='utf-8'):
    a, t, s, n = line.rstrip('\n').split('\t', 3)
    syms.append((int(a, 16), n))
syms.sort()
exact = {}
for a, n in syms:
    exact.setdefault(a, n)
addrs = [a for a, _ in syms]

def sym_containing(a):
    lo, hi = 0, len(addrs) - 1
    best = None
    while lo <= hi:
        mid = (lo + hi) // 2
        if addrs[mid] <= a:
            best = addrs[mid]
            lo = mid + 1
        else:
            hi = mid - 1
    return (best, exact[best]) if best is not None else (None, None)

def stub_for(sel):
    name = '_objc_msgSend$' + sel
    for a, n in syms:
        if n.startswith(name) and n.endswith('.island'):
            return a
    return None

sel = sys.argv[1]
stub = stub_for(sel)
print('stub', hex(stub) if stub else None)
if not stub:
    sys.exit()

# scan text for BL to stub
data = open(BIN, 'rb').read(TEXT_SIZE)
hits = []
for off in range(0, TEXT_SIZE - 4, 4):
    w = struct.unpack_from('<I', data, off)[0]
    if (w & 0xFC000000) == 0x94000000:
        imm = w & 0x03FFFFFF
        if imm & 0x02000000:
            imm -= 0x04000000
        tgt = TEXT_VM + off + imm * 4
        if tgt == stub:
            hits.append(TEXT_VM + off)
print('callsites', len(hits))
for h in hits[:40]:
    a, n = sym_containing(h)
    print(f'  {h:#x}  in {n}  ({a:#x}+{h-a:#x})')
