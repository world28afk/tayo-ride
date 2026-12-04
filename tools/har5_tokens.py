import base64
import io
import json

d = json.load(io.open('refer/proxypin_export_2026-12-04(3).har', encoding='utf-8'))
out = io.open('analysis/out/har5_tokens.txt', 'w', encoding='utf-8')
seen = {}
for i, e in enumerate(d['log']['entries']):
    for h in e['request'].get('headers', []):
        if h['name'].lower() == 'x-token':
            token = h['value'].strip()
            if token not in seen:
                seen[token] = (i, e['request']['url'])
            break

for token, (i, url) in seen.items():
    scope = ''
    parts = token.split('.')
    if len(parts) >= 2:
        p = parts[1].replace('-', '+').replace('_', '/')
        p += '=' * (-len(p) % 4)
        try:
            payload = json.loads(base64.b64decode(p))
            scope = payload.get('scope')
            sys = payload.get('sys')
        except Exception:
            sys = None
    else:
        sys = None
    out.write(f'[{i}] {url[:100]}\n  len={len(token)} sys={sys} scope={scope}\n  {token[:60]}...\n')
out.close()
print('unique tokens', len(seen))
