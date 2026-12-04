import re
s = open('analysis/tayo_strings.txt', encoding='utf-8', errors='replace').read()
seen = set()
for m in re.findall(r'[A-Za-z0-9_/\.\-]*(?:ashx|\.aspx)[^\s"\']{0,80}', s):
    if m not in seen:
        seen.add(m)
print(len(seen))
for x in sorted(seen):
    print(x)
