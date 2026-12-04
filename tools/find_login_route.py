import io
import re

s = io.open('analysis/out/h5_app.js', encoding='utf-8', errors='replace').read()
for m in re.finditer(r'name:"[Ll]ogin[^"]*"[^}]{0,400}', s):
    print(m.group(0)[:400])
    print('---')
for m in re.finditer(r'path:"/[^"]*login[^"]*"[^}]{0,300}', s):
    print(m.group(0)[:300])
    print('===')
