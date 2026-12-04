import http.cookiejar
import io
import urllib.parse
import urllib.request

jar = http.cookiejar.CookieJar()
opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
opener.addheaders = [
    ('User-Agent', 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1'),
    ('Accept', 'application/json, text/javascript, */*; q=0.01'),
    ('X-Requested-With', 'XMLHttpRequest'),
    ('Referer', 'https://m.zontes.com/BoxApp/UserCenter/Login.html'),
]
out = io.open('analysis/out/legacy_probe2.txt', 'w', encoding='utf-8')

# 先拿 cookie
try:
    r = opener.open('https://m.zontes.com/BoxApp/UserCenter/Login.html', timeout=30)
    out.write(f'GET login {r.status} cookies={[c.name for c in jar]}\n')
except Exception as e:
    out.write(f'GET login ERR {e}\n')

token = io.open('analysis/out/har2_token.txt', encoding='utf-8').read().strip()


def post(path, data):
    body = urllib.parse.urlencode(data).encode()
    req = urllib.request.Request('https://m.zontes.com/BoxApp/ashx/' + path, data=body, method='POST')
    req.add_header('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8')
    try:
        with opener.open(req, timeout=30) as r:
            return r.status, r.read().decode('utf-8', 'replace')
    except Exception as e:
        return 'ERR', str(e)


cases = [
    ('UserCenter/UserInfo.ashx', {'method': 'nowlogin', 'logintype': 'SPLogin', 'name': 'test', 'pwd': 'x', 'ACCESSTOKEN': ''}),
    ('DataService/DataService.ashx', {'method': 'getHomeData', 'ACCESSTOKEN': token}),
    ('UserCenter/UserInfo.ashx', {'method': 'getUserInfo', 'ACCESSTOKEN': token}),
]
for path, data in cases:
    status, body = post(path, data)
    out.write(f'=== {path} {data.get("method")} -> {status}\n{body[:1000]}\n\n')
out.close()
print('done')
