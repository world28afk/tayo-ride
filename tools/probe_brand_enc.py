import time
import urllib.error
import urllib.parse
import urllib.request

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"

word = "升仕"

variants = [
    ("utf8", word.encode("utf-8")),
    ("double-utf8", word.encode("utf-8").decode("latin-1").encode("utf-8")),
    ("gbk", word.encode("gbk")),
    ("utf16le", word.encode("utf-16-le")),
]


def attempt(raw_brand, label):
    body = urllib.parse.urlencode(
        {
            "grant_type": "password",
            "usercode": "13800000000",
            "credential": "test123456",
            "brand": raw_brand.decode("latin-1"),
            "lang": "CH",
            "sys": "209",
        },
        encoding="latin-1",
    ).encode()
    req = urllib.request.Request(URL, data=body, method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded; charset=utf-8")
    req.add_header("Authorization", BASIC)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return r.status, r.read().decode("utf-8", "replace")[:200]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:200]
    except Exception as e:
        return "ERR", str(e)[:120]


for label, raw in variants:
    status, body = attempt(raw, label)
    print(f"{label:12s} -> {status} {body}")
    time.sleep(8)
