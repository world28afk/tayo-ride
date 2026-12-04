import re, sys, os, collections

s = open('analysis/tayo_strings.txt', encoding='utf-8', errors='replace').read()
os.makedirs('analysis/out', exist_ok=True)

paths = sorted(set(re.findall(r'/Users/[^\x00\n"]*?\.(?:m|mm|h|cpp|swift|storyboard|xib|pch)', s)))
print('source paths:', len(paths))
open('analysis/out/source_paths.txt', 'w', encoding='utf-8').write('\n'.join(paths))

# ObjC selectors: -[Class sel] / +[Class sel]
sels = re.findall(r'^[+-]\[([A-Za-z0-9_]+) ([^\]]+)\]$', s, re.M)
print('selectors:', len(sels))
byclass = collections.defaultdict(list)
for c, sel in sels:
    byclass[c].append(sel)
open('analysis/out/selectors.txt', 'w', encoding='utf-8').write(
    '\n'.join(f'{c}\t{sel}' for c, sel in sels))

print('classes with selectors:', len(byclass))
top = sorted(byclass.items(), key=lambda kv: -len(kv[1]))[:40]
for c, v in top:
    print(f'  {c}: {len(v)}')

# unique selectors sorted
uniq = sorted(set(sel for _, sel in sels))
open('analysis/out/selectors_uniq.txt', 'w', encoding='utf-8').write('\n'.join(uniq))
