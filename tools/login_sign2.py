import hashlib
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
out = io.open("analysis/out/login_sign2.txt", "w", encoding="utf-8")
md5pw = hashlib.md5(PASSWORD.encode()).hexdigest()


def attempt(label, form):
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("X-Request-DeviceId", DEVICE)
    req.add_header("X-Request-DeviceModel", "iPhone")
    req.add_header("X-Request-AppVersion", "1.67")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            status, text = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        status, text = "ERR", str(e)
    out.write(f"{label:30s} -> {status} {text[:220]}\n")
    out.flush()


base = {"grant_type": "password", "usercode": ACCOUNT, "credential": md5pw,
        "sys": "209", "brand": "升仕", "lang": "CH"}

inputs = {
    "device": DEVICE,
    "device+1.67": DEVICE + "1.67",
    "1.67+device": "1.67" + DEVICE,
    "device+209": DEVICE + "209",
    "device+ios": DEVICE + "ios",
}

for name, raw in inputs.items():
    sign = "01:" + hashlib.md5(raw.encode()).hexdigest()
    attempt(name, dict(base, deviceSign=sign))
    time.sleep(3)
out.close()
print("done")
