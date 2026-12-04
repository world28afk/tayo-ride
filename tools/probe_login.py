import json
import urllib.parse
import urllib.request

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
ACCOUNT = "13800000000"
PASSWORD = "test123456"

cases = [
    ("brand=209 sys=209", {"brand": "209", "sys": "209"}),
    ("brand=ios sys=209", {"brand": "ios", "sys": "209"}),
    ("brand=209 sys=ios", {"brand": "209", "sys": "ios"}),
    ("brand=ZT  sys=209", {"brand": "ZT", "sys": "209"}),
    ("brand=ZS  sys=209", {"brand": "ZS", "sys": "209"}),
    ("brand=SS  sys=209", {"brand": "SS", "sys": "209"}),
    ("brand=升仕 sys=209", {"brand": "升仕", "sys": "209"}),
    ("brand=2   sys=209", {"brand": "2", "sys": "209"}),
    ("omit brand", {"sys": "209"}),
    ("omit sys", {"brand": "209"}),
    ("brand=209 sys=1", {"brand": "209", "sys": "1"}),
]


def attempt(extra):
    form = {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
            "lang": "CH"}
    form.update(extra)
    data = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(URL, data=data, method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("User-Agent", "TayoRide/0.1.0 (iOS 17.0)")
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read().decode("utf-8", "replace")[:300]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:300]
    except Exception as e:
        return "ERR", str(e)[:200]


for label, extra in cases:
    status, body = attempt(extra)
    print(f"{label:22s} -> {status} {body}")
