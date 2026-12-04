import io
import re

s = open('analysis/tayo_u8.txt', encoding='utf-8', errors='replace').read()
out = io.open('analysis/out/u_cmds.txt', 'w', encoding='utf-8')

pat = re.compile(r'\*U[A-Za-z][A-Za-z0-9_\-]{1,24}[,;:#]')
seen = set()
for m in pat.finditer(s):
    seen.add(m.group(0))
for x in sorted(seen):
    out.write(x + '\n')

out.write('---- context around *U ----\n')
for m in re.finditer(r'\*U[A-Za-z]{2,}', s):
    i = m.start()
    out.write(repr(s[max(0, i - 60): i + 90]) + '\n')

out.close()
print('done')
