import io
import re
import sys
sys.path.insert(0, 'tools')
import disas

d = disas._f
d.seek(0)
blob = d.read()
out = io.open('analysis/out/star_u.txt', 'w', encoding='utf-8')
for m in re.finditer(rb'\*U[A-Za-z]{1,12},', blob):
    s = m.group().decode('latin-1')
    out.write(f'{hex(m.start())}  {s}\n')
out.close()
print('done')
