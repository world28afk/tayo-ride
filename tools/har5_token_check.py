import base64
import io
import json
import urllib.error
import urllib.request

d = json.load(io.open('refer/proxypin_export_2026-12-04(3).har', encoding='utf-8'))
mall = None
app = None
for i, e in enumerate(d['log']['entries']):
    if i == 3:
        body = e['response']['content']['text']
        try:
            body = body.encode('latin-1').decode('utf-8')
        except Exception:
            pass
        mall = json.loads(body)['data']['accessToken']
    for h in e['request'].get('headers', []):
        if h['name'].lower() == 'x-token' and len(h['value']) > 100:
            if i >= 199:
                app = h['value'].strip()
            elif mall is None:
                pass

print('mall', bool(mall), len(mall or ''))
print('app', bool(app), len(app or ''))
print('same', mall == app)

out = io.open('analysis/out/har5_token_check.txt', 'w', encoding='utf-8')


def check(token, label):
    for url in [
        'https://tbox.zontesmotor.com/zontespkeapp/api/pkeapp/motor/getMyMotorList?source=myList',
        'https://tbox.zontesmotor.com/zontespkeapp/api/pkeapp/gx/pke/carData/getHomeData',
    ]:
        req = urllib.request.Request(url)
        req.add_header('X-Token', token)
        try:
            with urllib.request.urlopen(req, timeout=20) as r:
                out.write(f'{label} {url.split("/api/")[-1]} -> {r.status} {r.read()[:100]}\n')
        except urllib.error.HTTPError as e:
            out.write(f'{label} {url.split("/api/")[-1]} -> {e.code} {e.read()[:100]}\n')
        except Exception as e:
            out.write(f'{label} {url.split("/api/")[-1]} -> ERR {e}\n')


if mall:
    check(mall, 'mall')
if app:
    check(app, 'app')
out.close()
print('done')
