import sys
targets = [0x1074c7f08, 0x1074c9484, 0x1074c7cfc, 0x1074c82e8, 0x1074cc3a0, 0x1074cc3c4, 0x1074c8100]
syms = []
for line in open('analysis/out/symbols.tsv', encoding='utf-8'):
    a, t, s, n = line.rstrip('\n').split('\t', 3)
    syms.append((int(a, 16), n, int(t, 16)))
syms.sort()
for t in targets:
    near = [x for x in syms if abs(x[0] - t) < 0x40]
    print(hex(t), [(hex(a), n, hex(ty)) for a, n, ty in near][:6])
