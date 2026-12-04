import io
import json
import urllib.parse
import urllib.request

base = 'https://m.zontes.com/BoxApp/ashx/'
token = io.open('analysis/out/har2_token.txt', encoding='utf-8').read().strip()
out = io.open('analysis/out/legacy_probe.txt', 'w', encoding='utf-8')


def post(path, data):
    body = urllib.parse.urlencode(data).encode()
    req = urllib.request.Request(base + path, data=body, method='POST')
    req.add_header('Content-Type', 'application/x-www-form-urlencoded')
    req.add_header('User-Agent', 'Mozilla/5.0')
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode('utf-8', 'replace')
    except Exception as e:
        return 'ERR', str(e)


cases = [
    ('UserCenter/UserInfo.ashx', {'method': 'nowlogin', 'logintype': 'SPLogin', 'name': 'test', 'pwd': 'x', 'ACCESSTOKEN': ''}),
    ('DataService/DataService.ashx', {'method': 'getHomeData', 'ACCESSTOKEN': token}),
    ('Index/Index.ashx', {'method': 'getMyMotorList', 'ACCESSTOKEN': token}),
    ('UserCenter/UserInfo.ashx', {'method': 'getUserInfo', 'ACCESSTOKEN': token}),
]
for path, data in cases:
    status, body = post(path, data)
    out.write(f'=== {path} {data.get("method")} -> {status}\n{body[:800]}\n\n')
out.close()
print('done')
