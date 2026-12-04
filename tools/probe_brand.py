import itertools
import time
import urllib.error
import urllib.parse
import urllib.request

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"

candidates = [
    "cn", "CN", "zh", "ZH", "en", "EN", "zt", "ZT", "zs", "ZS", "ss", "SS",
    "ty", "TY", "mc", "MC", "m1", "M1", "01", "10", "20", "21", "90", "99",
    "00", "11", "22", "88", "66", "55", "33", "ab", "AB", "zs", "Zt", "zT",
    "升仕", "摩托", "中国", "大陆", "升仕", "正三", "宗申", "台州",
    "Tayo", "tayo", "ZONTES", "zontes", "ZTES", "ZNTS",
]


def attempt(brand):
    form = {
        "grant_type": "password",
        "usercode": "13800000000",
        "credential": "test123456",
        "brand": brand,
        "lang": "CH",
        "sys": "209",
    }
    data = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(URL, data=data, method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return r.status, r.read().decode("utf-8", "replace")[:200]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:200]
    except Exception as e:
        return "ERR", str(e)[:120]


seen = set()
for brand in candidates:
    if brand in seen:
        continue
    seen.add(brand)
    status, body = attempt(brand)
    mark = "  " if status == 400 else ">>"
    print(f"{mark} brand={brand!r:12s} -> {status} {body}")
    time.sleep(0.25)
