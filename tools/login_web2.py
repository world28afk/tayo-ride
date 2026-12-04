import io
import json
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
out = io.open("analysis/out/login_web2.txt", "w", encoding="utf-8")

variants = [
    ("web sys=212 plain", {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
                           "sys": "212", "brand": "升仕", "lang": "CH"}),
    ("web sys=212 md5", {"grant_type": "password", "usercode": ACCOUNT,
                         "credential": __import__("hashlib").md5(PASSWORD.encode()).hexdigest(),
                         "sys": "212", "brand": "升仕", "lang": "CH"}),
    ("app sys=209 plain", {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
                           "sys": "209", "brand": "升仕", "lang": "CH"}),
    ("app sys=209 md5", {"grant_type": "password", "usercode": ACCOUNT,
                         "credential": __import__("hashlib").md5(PASSWORD.encode()).hexdigest(),
                         "sys": "209", "brand": "升仕", "lang": "CH"}),
]


def attempt(label, form):
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("X-Request-DeviceId", DEVICE)
    req.add_header("X-Request-DeviceModel", "iPhone")
    req.add_header("X-Request-AppVersion", "1.67")
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            status, text = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        status, text = "ERR", str(e)
    out.write(f"{label:24s} -> {status} {text[:400]}\n")
    out.flush()
    return text


for label, form in variants:
    attempt(label, form)
    time.sleep(3)
out.close()
print("done")
