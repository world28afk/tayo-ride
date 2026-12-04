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
MODEL = "iPhone"
VER = "1.67"
out = io.open("analysis/out/login_sign3.txt", "w", encoding="utf-8")
md5pw = hashlib.md5(PASSWORD.encode()).hexdigest()


def attempt(label, form):
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("X-Request-DeviceId", DEVICE)
    req.add_header("X-Request-DeviceModel", MODEL)
    req.add_header("X-Request-AppVersion", VER)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            status, text = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        status, text = "ERR", str(e)
    out.write(f"{label:26s} -> {status} {text[:200]}\n")
    out.flush()


base = {"grant_type": "password", "usercode": ACCOUNT, "credential": md5pw,
        "sys": "209", "brand": "升仕", "lang": "CH"}

combos = {
    "id+model+ver": DEVICE + MODEL + VER,
    "id+ver+model": DEVICE + VER + MODEL,
    "model+id+ver": MODEL + DEVICE + VER,
    "id+ver": DEVICE + VER,
    "ver+id": VER + DEVICE,
}

for name, raw in combos.items():
    sign = "01:" + hashlib.md5(raw.encode()).hexdigest()
    attempt(name, dict(base, deviceSign=sign))
    time.sleep(3)
out.close()
print("done")
