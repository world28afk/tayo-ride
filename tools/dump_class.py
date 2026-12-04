import sys, collections

targets = sys.argv[1:] or ['DYMotoBLEController', 'BLEViewModel', 'BoxUpFirewareController']
by = collections.defaultdict(list)
for line in open('analysis/out/selectors.txt', encoding='utf-8'):
    c, _, sel = line.rstrip('\n').partition('\t')
    by[c].append(sel)

for t in targets:
    print('=' * 20, t, len(by.get(t, [])))
    for s in sorted(set(by.get(t, []))):
        print('   ', s)
