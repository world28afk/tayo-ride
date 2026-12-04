import io
import re

s = open('analysis/tayo_u8.txt', encoding='utf-8', errors='replace').read()
out = io.open('analysis/out/at_cmds.txt', 'w', encoding='utf-8')

seen = set()
for m in re.finditer(r'AT\+[A-Za-z0-9_]{2,40}', s):
    seen.add(m.group(0))
for x in sorted(seen):
    out.write(x + '\n')

out.write('---- context ----\n')
for m in re.finditer(r'AT\+[A-Za-z0-9_]{2,40}', s):
    i = m.start()
    out.write(repr(s[max(0, i - 80): i + 120]) + '\n')

out.close()
print('done')
