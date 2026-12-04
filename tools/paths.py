import re
s = open('analysis/tayo_strings.txt', encoding='utf-8', errors='replace').read()
seen = set()
for m in re.findall(r'/pkeapp/[A-Za-z0-9_/\-\.]+', s):
    seen.add(m)
print(len(seen))
for x in sorted(seen):
    print(x)
