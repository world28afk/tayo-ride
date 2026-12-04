import re

s = open('analysis/tayo_u8.txt', encoding='utf-8', errors='replace').read()
seen = set()
for m in re.findall(r'/(?:auth|uac|ma|drp)[A-Za-z0-9_/\-]{2,60}', s):
    if m not in seen:
        seen.add(m)
for x in sorted(seen):
    print(x)
