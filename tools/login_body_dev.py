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
out = io.open("analysis/out/login_body_dev.txt", "w", encoding="utf-8")
md5 = hashlib.md5(PASSWORD.encode()).hexdigest()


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
    out.write(f"{label:34s} -> {status} {text[:260]}\n")
    out.flush()


base = {"grant_type": "password", "usercode": ACCOUNT, "credential": md5,
        "brand": "209", "lang": "CH", "sys": "209"}

attempt("+deviceId body", dict(base, deviceId=DEVICE))
time.sleep(3)
attempt("+deviceMac body", dict(base, deviceMac=DEVICE))
time.sleep(3)
attempt("+deviceId+deviceMac", dict(base, deviceId=DEVICE, deviceMac=DEVICE))
out.close()
print("done")
