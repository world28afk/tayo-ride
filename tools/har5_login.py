import io
import json

path = 'refer/proxypin_export_2026-12-04(3).har'
d = json.load(io.open(path, encoding='utf-8'))
out = io.open('analysis/out/har5_login.txt', 'w', encoding='utf-8')


def fix(s):
    try:
        return s.encode('latin-1').decode('utf-8')
    except Exception:
        return s


for idx in [1, 3, 227]:
    e = d['log']['entries'][idx]
    out.write('=' * 100 + '\n')
    out.write(f"[{idx}] {e['request']['method']} {e['request']['url']}\n")
    out.write('--- REQUEST HEADERS\n')
    for h in e['request'].get('headers', []):
        out.write(f"{h['name']}: {h['value'][:200]}\n")
    pd = e['request'].get('postData', {})
    if pd:
        out.write(f"--- BODY mime={pd.get('mimeType')}\n")
        out.write(fix(pd.get('text', ''))[:3000] + '\n')
    r = e['response']
    out.write(f"--- RESPONSE {r.get('status')}\n")
    for h in r.get('headers', []):
        if h['name'].lower() in ('content-type', 'content-length', 'result-status', 'x-mgw-http-code'):
            out.write(f"{h['name']}: {h['value']}\n")
    body = r.get('content', {}).get('text', '')
    out.write(fix(body)[:3000] + '\n\n')

out.close()
print('done')
