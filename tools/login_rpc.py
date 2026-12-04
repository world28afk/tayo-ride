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
out = io.open("analysis/out/login_rpc.txt", "w", encoding="utf-8")

md5 = hashlib.md5(PASSWORD.encode()).hexdigest()
form = {"grant_type": "password", "usercode": ACCOUNT, "credential": md5,
        "brand": "209", "lang": "CH", "sys": "209"}
body = urllib.parse.urlencode(form)
ts = str(int(time.time() * 1000))


def attempt(label, extra):
    req = urllib.request.Request(URL, data=body.encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("X-Request-DeviceId", DEVICE)
    req.add_header("X-Request-DeviceModel", "iPhone")
    req.add_header("X-Request-AppVersion", "1.67")
    for k, v in extra.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            status, text = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        status, text = "ERR", str(e)
    out.write(f"{label:34s} -> {status} {text[:250]}\n")
    out.flush()


attempt("Operation-Type", {"Operation-Type": "com.tayo.msbox.login"})
time.sleep(3)
attempt("+ X-Request-Data/Ts", {"Operation-Type": "com.tayo.msbox.login",
                                "X-Request-Data": body, "X-Request-Ts": ts})
time.sleep(3)
attempt("+ fake x-mpaas-sign", {"Operation-Type": "com.tayo.msbox.login",
                                "X-Request-Data": body, "X-Request-Ts": ts,
                                "x-mpaas-sign": "test"})
out.close()
print("done")
