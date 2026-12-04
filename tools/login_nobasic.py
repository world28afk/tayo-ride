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
UA = "sheng shi zhi neng/1.67 (iPhone; iOS 27.0; Scale/3.00)"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
out = io.open("analysis/out/login_nobasic.txt", "w", encoding="utf-8")
md5pw = hashlib.md5(PASSWORD.encode()).hexdigest()


def attempt(label, form, headers):
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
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


base209 = {"grant_type": "password", "usercode": ACCOUNT, "credential": md5pw,
           "sys": "209", "brand": "升仕", "lang": "CH"}
base212 = {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
           "sys": "212", "brand": "升仕", "lang": "CH"}

cases = [
    ("209 no-basic UA", base209, {"User-Agent": UA}),
    ("209 no-basic UA+did", base209, {"User-Agent": UA, "X-Request-DeviceId": DID}),
    ("209 no-basic only", base209, {}),
    ("212 no-basic UA", base212, {"User-Agent": UA}),
    ("209 basic+UA", base209, {"User-Agent": UA, "Authorization": BASIC}),
]

for label, form, headers in cases:
    s, b = attempt(label, form, headers)
    out.write(f"{label:22s} -> {s} {b[:240]}\n")
    out.flush()
    time.sleep(3)
out.close()
print("done")
