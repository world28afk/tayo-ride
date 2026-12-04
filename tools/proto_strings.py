import re, sys

s = open('analysis/tayo_strings.txt', encoding='utf-8', errors='replace').read()
lines = s.split('\n')
pat = re.compile(r'^\*[A-Za-z]{2}[,;:]')
hits = [l for l in lines if pat.match(l)]
seen = set()
for h in hits:
    if h not in seen:
        seen.add(h)
print('hits', len(seen))
for h in sorted(seen):
    print(repr(h[:200]))
