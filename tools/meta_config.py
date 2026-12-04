import io
import json

p = r'analysis/tayo/Payload/升仕智能.app/meta.config'
raw = io.open(p, encoding='utf-8', errors='replace').read()
try:
    d = json.loads(raw)
except Exception as e:
    print('parse error', e)
    print(raw[:2000])
    raise SystemExit

for k, v in d.items():
    if isinstance(v, str) and len(v) > 200:
        print(k, '=', f'<{len(v)} chars>', v[:80])
    else:
        print(k, '=', v)
