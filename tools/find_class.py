import collections, re, sys

by = collections.defaultdict(list)
for line in open('analysis/out/selectors.txt', encoding='utf-8'):
    c, _, sel = line.rstrip('\n').partition('\t')
    by[c].append(sel)

kw = sys.argv[1] if len(sys.argv) > 1 else ''
cls = sorted(c for c in by if kw.lower() in c.lower())
print(len(cls), 'classes matching', kw)
for c in cls:
    print(f'{c}  ({len(by[c])})')
