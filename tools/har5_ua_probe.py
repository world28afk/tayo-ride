import base64
import io
import json
import urllib.error
import urllib.parse
import urllib.request

out = io.open('analysis/out/har5_ua_probe.txt', 'w', encoding='utf-8')
USER = '17686931889'
PWD = 'qazxswqwe123.'
DEVICE_ID = 'aulkt2IFh3gDAHUeZdPCegeD'
URL = 'https://m.zontes.com/zontesapp/api/auth/oauth2/token'
APP_UA = '%E5%8D%87%E4%BB%95%E6%99%BA%E8%83%BD/197 CFNetwork/3896.100.1.2.1 Darwin/27.0.0'


def attempt(label, headers, extra=None):
    form = {
        'grant_type': 'password',
        'usercode': USER,
        'credential': PWD,
        'sys': '209',
        'brand': '升仕',
        'lang': 'CH',
    }
    if extra:
        form.update(extra)
    body = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(URL, data=body, method='POST')
    req.add_header('Content-Type', 'application/x-www-form-urlencoded')
    req.add_header('Origin', 'https://m.zontes.com')
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            status, text = r.status, r.read().decode('utf-8', 'replace')
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode('utf-8', 'replace')
    except Exception as e:
        status, text = 'ERR', str(e)
    out.write(f'=== {label} -> {status}\n{text[:300]}\n\n')


app_headers = {
    'User-Agent': APP_UA,
    'appid': 'ALIPUBF8E25C4190939',
    'productid': 'ALIPUBF8E25C4190939_IOS',
    'platform': 'IOS',
    'x-request-appversion': '1.67',
    'x-request-deviceid': DEVICE_ID,
    'x-request-devicemodel': 'iPhone 17 Pro',
    'workspaceid': 'dev',
    'productversion': '10.2.3.1',
}
attempt('app ua + headers', app_headers)
attempt('app ua + clientType', {**app_headers, 'clientType': 'iOS'})
attempt('app ua + X-Request-ClientType', {**app_headers, 'X-Request-ClientType': 'APP'})
attempt('app ua + referer', {**app_headers, 'Referer': 'https://m.zontes.com/zontesapp/'})
attempt('app ua + appId field', app_headers, {'appId': 'ALIPUBF8E25C4190939', 'clientType': 'iOS'})
out.close()
print('done')
