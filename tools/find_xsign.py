import struct
import sys

sys.path.insert(0, 'tools')
import disas

TEXT_VM = 0x100000000
TEXT_SIZE = 0xc96c000
data = open(disas.BIN, 'rb').read()

stub = None
for a, n in disas.syms:
    if n.startswith('_objc_msgSend$setValue:forHTTPHeaderField:') and n.endswith('.island'):
        stub = a
        break
print('stub', hex(stub))

calls = []
for off in range(0, TEXT_SIZE - 4, 4):
    w = struct.unpack_from('<I', data, off)[0]
    if (w & 0xFC000000) == 0x94000000:
        imm = w & 0x03FFFFFF
        if imm & 0x02000000:
            imm -= 0x04000000
        if TEXT_VM + off + imm * 4 == stub:
            calls.append(TEXT_VM + off)

print('callsites', len(calls))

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


seen = set()
for c in calls:
    start = containing(c)
    if start in seen:
        continue
    seen.add(start)
    lits = []
    for line in disas.disas(start, 600):
        if '; ' in line:
            lits.append(line.split('; ', 1)[1])
    joined = ' | '.join(lits)
    if 'X-SIGN' in joined or 'X-Sign' in joined or 'sign' in joined.lower()[:4000]:
        print('---', hex(c), disas.exact.get(start, '?'))
        for l in lits[:40]:
            print('    ', l)
