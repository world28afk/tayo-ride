import io
import re

s = io.open('analysis/out/h5_app.js', encoding='utf-8', errors='replace').read()
print('size', len(s))

for key in ['oauth2', 'access_token', 'usercode', 'credential', 'brand', 'X-Request', 'app-version', 'sys=']:
    idxs = [m.start() for m in re.finditer(re.escape(key), s)][:3]
    print(f'--- {key} ({len(idxs)} shown) ---')
    for i in idxs:
        print(repr(s[max(0, i - 160): i + 200]))
