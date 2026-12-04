import time
import urllib.error
import urllib.parse
import urllib.request

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"

sys_values = ["209", "210", "208", "200", "1", "2", "3", "ios", "android", "iphone"]
brand_values = ["209", "ios", "iphone", "android", "zt", "ZT", "升仕", "1", "2"]


def attempt(sys, brand):
    form = {
        "grant_type": "password",
        "usercode": "13800000000",
        "credential": "test123456",
        "brand": brand,
        "lang": "CH",
        "sys": sys,
    }
    data = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(URL, data=data, method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return r.status, r.read().decode("utf-8", "replace")[:160]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:160]
    except Exception as e:
        return "ERR", str(e)[:100]


for sys_v in sys_values:
    for brand in brand_values:
        status, body = attempt(sys_v, brand)
        if status != 400:
            print(f">> sys={sys_v!r:10s} brand={brand!r:10s} -> {status} {body}")
        time.sleep(0.05)
print("matrix done")
