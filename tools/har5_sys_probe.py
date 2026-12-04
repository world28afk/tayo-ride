import base64
import io
import json
import urllib.error
import urllib.parse
import urllib.request

out = io.open('analysis/out/har5_sys_probe.txt', 'w', encoding='utf-8')
USER = '17686931889'
PWD = 'qazxswqwe123.'

TOKEN_URL = 'https://m.zontes.com/zontesapp/api/auth/oauth2/token'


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


def login(sys, credential, extra=None):
    form = {
        'grant_type': 'password',
        'usercode': USER,
        'credential': credential,
        'sys': sys,
        'brand': '升仕',
        'lang': 'CH',
    }
    if extra:
        form.update(extra)
    body = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(TOKEN_URL, data=body, method='POST')
    req.add_header('Content-Type', 'application/x-www-form-urlencoded')
    req.add_header('Origin', 'https://m.zontes.com')
    req.add_header('User-Agent', 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148')
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode('utf-8', 'replace')
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode('utf-8', 'replace')
    except Exception as e:
        return 'ERR', str(e)


def vehicle_check(token):
    req = urllib.request.Request('https://tbox.zontesmotor.com/zontespkeapp/api/pkeapp/motor/getMyMotorList?source=myList')
    req.add_header('X-Token', token)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read().decode('utf-8', 'replace')[:200]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode('utf-8', 'replace')[:200]
    except Exception as e:
        return 'ERR', str(e)


for sys in ['209', '210', '211', '208', '213', '214', '215', '216', '217', '218', '200', '201']:
    status, body = login(sys, PWD)
    out.write(f'=== sys={sys} plain -> {status}\n{body[:400]}\n')
    try:
        obj = json.loads(body)
        token = obj.get('data', {}).get('accessToken')
    except Exception:
        token = None
    if token:
        payload = decode(token) or {}
        out.write(f'  scope={payload.get("scope")} sys={payload.get("sys")}\n')
        vstatus, vbody = vehicle_check(token)
        out.write(f'  vehicle -> {vstatus} {vbody[:160]}\n')
    out.write('\n')

out.close()
print('done')
