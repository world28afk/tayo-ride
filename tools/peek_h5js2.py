import io
import re

s = io.open('analysis/out/h5_app.js', encoding='utf-8', errors='replace').read()

for key in ['grant_type', 'password', 'loginType', 'clientId', 'client_id', 'X-Token', 'headers', 'Authorization', 'Basic ']:
    idxs = [m.start() for m in re.finditer(re.escape(key), s)][:4]
    print(f'=== {key} ===')
    for i in idxs:
        print(repr(s[max(0, i - 220): i + 260]))
