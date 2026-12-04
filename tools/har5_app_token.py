import io
import json

d = json.load(io.open('refer/proxypin_export_2026-12-04(3).har', encoding='utf-8'))
tokens = []
for e in d['log']['entries']:
    for h in e['request'].get('headers', []):
        if h['name'].lower() == 'x-token':
            token = h['value'].strip()
            if token and token not in tokens:
                tokens.append(token)
            break
# 选 sys=209 的那个（车辆权限）
import base64
app = None
for token in tokens:
    parts = token.split('.')
    if len(parts) < 2:
        continue
    p = parts[1].replace('-', '+').replace('_', '/')
    p += '=' * (-len(p) % 4)
    try:
        payload = json.loads(base64.b64decode(p))
    except Exception:
        continue
    if payload.get('sys') == '209':
        app = token
        break
io.open('analysis/out/har5_app_token.txt', 'w', encoding='utf-8').write(app or '')
print('tokens', len(tokens), 'app', bool(app), len(app or ''))
