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
out = io.open("analysis/out/login_sign.txt", "w", encoding="utf-8")


def attempt(label, extra_headers):
    form = {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
            "brand": "209", "lang": "CH", "sys": "209"}
    body = urllib.parse.urlencode(form)
    req = urllib.request.Request(URL, data=body.encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("X-Request-DeviceId", DEVICE)
    req.add_header("X-Request-DeviceModel", "iPhone")
    req.add_header("X-Request-AppVersion", "1.67")
    for k, v in extra_headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            status, text = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        status, text = "ERR", str(e)
    out.write(f"{label:28s} -> {status} {text[:200]}\n")
    out.flush()
    return body


first_body = attempt("X-SIGN=test", {"X-SIGN": "test"})
time.sleep(3)
attempt("X-SIGN=md5(body)", {"X-SIGN": hashlib.md5(first_body.encode()).hexdigest()})
time.sleep(3)
attempt("X-SIGN=md5(body+device)", {"X-SIGN": hashlib.md5((first_body + DEVICE).encode()).hexdigest()})
time.sleep(3)
attempt("X-CLIENT + X-APP-ID", {"X-CLIENT": "tayo", "X-APP-ID": "com.tayo.msbox"})
out.close()
print("done")
