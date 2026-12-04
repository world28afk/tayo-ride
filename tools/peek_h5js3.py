import io
import re

s = io.open('analysis/out/h5_app.js', encoding='utf-8', errors='replace').read()

for key in ['LOGIN_TYPE', 'LOGIN_SYS', 'usercode:', 'sys:', 'oauth2/token']:
    idxs = [m.start() for m in re.finditer(re.escape(key), s)][:5]
    print(f'=== {key} ({len(idxs)}) ===')
    for i in idxs:
        print(repr(s[max(0, i - 300): i + 320]))
        print()
