import struct, sys
sys.path.insert(0, 'tools')
import disas

TEXT_VM = 0x100000000
TEXT_SIZE = 0xc96c000
data = open(disas.BIN, 'rb').read(TEXT_SIZE)
addrs = [a for a, _ in disas.syms]

def containing(a):
    lo, hi = 0, len(addrs) - 1
    best = None
    while lo <= hi:
        mid = (lo + hi) // 2
        if addrs[mid] <= a:
            best = addrs[mid]
            lo = mid + 1
        else:
            hi = mid - 1
    return best

def stub_for(sel):
    name = '_objc_msgSend$' + sel
    for a, n in disas.syms:
        if n.startswith(name) and n.endswith('.island'):
            return a
    return None

sel = sys.argv[1]
stub = stub_for(sel)
if not stub:
    print('no stub', sel)
    sys.exit()

hits = []
for off in range(0, TEXT_SIZE - 4, 4):
    w = struct.unpack_from('<I', data, off)[0]
    if (w & 0xFC000000) == 0x94000000:
        imm = w & 0x03FFFFFF
        if imm & 0x02000000:
            imm -= 0x04000000
        if TEXT_VM + off + imm * 4 == stub:
            hits.append(TEXT_VM + off)

print('selector', sel, 'callsites', len(hits))
for h in hits:
    start = containing(h)
    name = disas.exact.get(start, '?')
    print('---', hex(h), name)
    lines = disas.disas(start, 400)
    for line in lines:
        if '; ' in line:
            print('    ', line.split('; ', 1)[1])
