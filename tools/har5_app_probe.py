import base64
import hashlib
import io
import json
import urllib.error
import urllib.parse
import urllib.request

out = io.open('analysis/out/har5_app_probe.txt', 'w', encoding='utf-8')
USER = '17686931889'
PWD = 'qazxswqwe123.'
DEVICE_ID = 'aulkt2IFh3gDAHUeZdPCegeD'
URL = 'https://m.zontes.com/zontesapp/api/auth/oauth2/token'


def decode(token):
    parts = token.split('.')
    if len(parts) < 2:
        return None
    p = parts[1].replace('-', '+').replace('_', '/')
    p += '=' * (-len(p) % 4)
    try:
        return json.loads(base64.b64decode(p))
    except Exception:
        return None


def attempt(label, headers, extra):
    form = {
        'grant_type': 'password',
        'usercode': USER,
        'credential': PWD,
        'sys': '209',
        'brand': '升仕',
        'lang': 'CH',
    }
    form.update(extra)
    body = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(URL, data=body, method='POST')
    req.add_header('Content-Type', 'application/x-www-form-urlencoded')
    req.add_header('Origin', 'https://m.zontes.com')
    req.add_header('User-Agent', 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148')
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            status, text = r.status, r.read().decode('utf-8', 'replace')
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode('utf-8', 'replace')
    except Exception as e:
        status, text = 'ERR', str(e)
    out.write(f'=== {label} -> {status}\n{text[:300]}\n')
    token = None
    try:
        token = json.loads(text).get('data', {}).get('accessToken')
    except Exception:
        pass
    if token:
        payload = decode(token) or {}
        out.write(f'  scope={payload.get("scope")} sys={payload.get("sys")}\n')
    out.write('\n')
    return token


attempt('appversion header', {'X-Request-AppVersion': '1.67'}, {})
attempt('app-version header', {'app-version': '1.67'}, {})
attempt('device headers', {'X-Request-AppVersion': '1.67', 'X-Request-DeviceId': DEVICE_ID, 'X-Request-DeviceModel': 'iPhone'}, {})
attempt('appVersion field', {}, {'appVersion': '1.67'})
attempt('version field', {}, {'version': '1.67'})
attempt('clientType', {'clientType': 'iOS', 'X-Request-AppVersion': '1.67'}, {})
attempt('deviceSign', {}, {'deviceSign': '01:' + hashlib.md5((DEVICE_ID + 'iPhone' + '1.67').encode()).hexdigest()})
attempt('all', {
    'X-Request-AppVersion': '1.67',
    'X-Request-DeviceId': DEVICE_ID,
    'X-Request-DeviceModel': 'iPhone',
    'clientType': 'iOS',
    'app-version': '1.67',
}, {'deviceSign': '01:' + hashlib.md5((DEVICE_ID + 'iPhone' + '1.67').encode()).hexdigest()})
out.close()
print('done')
