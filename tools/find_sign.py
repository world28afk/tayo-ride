import re

s = open('analysis/tayo_u8.txt', encoding='utf-8', errors='replace').read()
seen = set()
for m in re.findall(r'X-[A-Za-z0-9\-]{2,40}', s):
    if m.lower().startswith(('x-request', 'x-sign', 'x-auth', 'x-client', 'x-app', 'x-api')):
        seen.add(m)
for x in sorted(seen):
    print(x)
print('---- sign-ish ----')
seen2 = set()
for m in re.findall(r'[A-Za-z\-]{3,30}[Ss]ign[A-Za-z\-]{0,20}', s):
    if len(m) < 40:
        seen2.add(m)
for x in sorted(seen2)[:80]:
    print(x)
