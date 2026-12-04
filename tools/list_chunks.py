import io
import re

s = io.open('analysis/out/h5_app.js', encoding='utf-8', errors='replace').read()
names = sorted(set(re.findall(r'assets/[A-Za-z0-9_\-\.]+\.js', s)))
print(len(names))
for n in names:
    if any(k in n.lower() for k in ['login', 'auth', 'index']):
        print(n)
