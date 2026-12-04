import sys, re
sys.path.insert(0, 'tools')
import disas

sites = [0x10098765c, 0x100987b70, 0x1009881f0, 0x100988928, 0x100b3e344, 0x100b3e9f0,
         0x100c06dc0, 0x100c0719c, 0x100c07578, 0x100c079a8]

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

for s in sites:
    start = containing(s)
    print('=' * 20, hex(s), 'func', hex(start), disas.exact.get(start, '?'))
    for line in disas.disas(start, 400):
        if '; ' in line:
            print('  ', line.strip())
