import sys
sys.path.insert(0, 'tools')
import disas
addrs = [a for a, _ in disas.syms]
def containing(a):
    lo, hi = 0, len(addrs) - 1
    best = None
    while lo <= hi:
        mid = (lo + hi) // 2
        if addrs[mid] <= a:
            best = addrs[mid]; lo = mid + 1
        else:
            hi = mid - 1
    return best
for h in [int(x, 16) for x in sys.argv[1:]]:
    s = containing(h)
    print('=' * 20, hex(h), hex(s), disas.exact.get(s, '?'))
    print('\n'.join(disas.disas(s, 200)))
