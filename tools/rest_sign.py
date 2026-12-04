import hashlib
import io
import time
import urllib.error
import urllib.parse
import urllib.request

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
DID = "aulkt2IFh3gDAHUeZdPCegeD"
APPID = "ALIPUBF8E25C4190939"
APPKEY = "ALIPUBF8E25C4190939_IOS"
out = io.open("analysis/out/rest_sign.txt", "w", encoding="utf-8")
md5pw = hashlib.md5(PASSWORD.encode()).hexdigest()

form = {"grant_type": "password", "usercode": ACCOUNT, "credential": md5pw,
        "sys": "209", "brand": "升仕", "lang": "CH"}
body = urllib.parse.urlencode(form)
ts = "Q8/pHHj"


def attempt(label, headers):
    req = urllib.request.Request(URL, data=body.encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


base = {"appid": APPID, "did": DID, "ts": ts, "productid": APPKEY, "platform": "IOS"}

variants = [
    ("no sign", base),
    ("sign=md5(body)", dict(base, sign=hashlib.md5(body.encode()).hexdigest())),
    ("sign=md5(op+body+ts)", dict(base, sign=hashlib.md5(
        ("com.tayo.msbox.login" + body + ts).encode()).hexdigest())),
    ("sign=md5(op+body+ts+key)", dict(base, sign=hashlib.md5(
        ("com.tayo.msbox.login" + body + ts + APPKEY).encode()).hexdigest())),
    ("sign=md5(key+op+body+ts)", dict(base, sign=hashlib.md5(
        (APPKEY + "com.tayo.msbox.login" + body + ts).encode()).hexdigest())),
]

for label, headers in variants:
    s, b = attempt(label, headers)
    out.write(f"{label:28s} -> {s} {b[:200]}\n")
    out.flush()
    time.sleep(3)
out.close()
print("done")
