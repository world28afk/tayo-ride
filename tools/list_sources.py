import re, collections, os

lines = open('analysis/out/source_paths.txt', encoding='utf-8').read().split('\n')
app = [p for p in lines if 'ZontesForiPhone' in p]
print('app files', len(app))
prefix = '/Users/zhangjb/Desktop/ZontesForiPhone_java_line/ZontesForiPhone/'
rels = sorted(set(p.replace(prefix, '') for p in app if p.startswith(prefix)))
dirs = collections.Counter('/'.join(r.split('/')[:2]) for r in rels)
print('\n-- dirs --')
for d, c in dirs.most_common(80):
    print(f'{c:4d}  {d}')
print('\n-- files --')
for r in rels:
    print(r)
