import hashlib
import io
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
DEVICE = str(uuid.uuid4()).upper()
out = io.open("analysis/out/login_web.txt", "w", encoding="utf-8")
md5 = hashlib.md5(PASSWORD.encode()).hexdigest()


def attempt(label, form, with_basic=True):
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    if with_basic:
        req.add_header("Authorization", BASIC)
    req.add_header("X-Request-DeviceId", DEVICE)
    req.add_header("X-Request-DeviceModel", "iPhone")
    req.add_header("X-Request-AppVersion", "1.67")
    req.add_header("Origin", "https://m.zontes.com")
    req.add_header("Referer", "https://m.zontes.com/")
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            status, text = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        status, text = "ERR", str(e)
    out.write(f"{label:40s} -> {status} {text[:300]}\n")
    out.flush()


base = {"grant_type": "password", "usercode": ACCOUNT, "credential": md5, "lang": "CH"}

attempt("sys=201", dict(base, sys="201"))
time.sleep(3)
attempt("sys=201 brand=209", dict(base, sys="201", brand="209"))
time.sleep(3)
attempt("sys=201 loginType=02", dict(base, sys="201", loginType="02"))
time.sleep(3)
attempt("sys=201 + type=ios", dict(base, sys="201", type="ios"))
time.sleep(3)
attempt("sys=201 no basic", dict(base, sys="201"), with_basic=False)
out.close()
print("done")
