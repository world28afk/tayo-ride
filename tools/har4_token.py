import io
import json

d = json.load(io.open('refer/proxypin_export_2026-12-04.har', encoding='utf-8'))
tokens = []
for e in d['log']['entries']:
    for h in e['request'].get('headers', []):
        if h['name'].lower() == 'x-token':
            token = h['value'].strip()
            if token and token not in tokens:
                tokens.append(token)
            break
io.open('analysis/out/har4_token.txt', 'w', encoding='utf-8').write('\n'.join(tokens))
print('tokens', len(tokens), [len(t) for t in tokens])
