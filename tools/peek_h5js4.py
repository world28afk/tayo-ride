import io
import re

s = io.open('analysis/out/h5_app.js', encoding='utf-8', errors='replace').read()

for key in ['HEADER_TOKEN_NAME', 'interceptors.request', 'Xn', 'setToken']:
    idxs = [m.start() for m in re.finditer(re.escape(key), s)][:4]
    print(f'=== {key} ({len(idxs)}) ===')
    for i in idxs:
        print(repr(s[max(0, i - 260): i + 300]))
        print()
