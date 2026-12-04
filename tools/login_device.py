import io
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
DEVICE = str(uuid.uuid4()).upper()
out = io.open("analysis/out/login_device.txt", "w", encoding="utf-8")

cases = [
    ("/pkeapp/gx/pke/loginInfo/isDifferentDevice", {"deviceMac": DEVICE}),
    ("/pkeapp/gx/pke/loginInfo/isDifferentDevice", {"deviceId": DEVICE}),
    ("/pkeapp/drp/register/getUserRole", {"deviceId": DEVICE}),
    ("/pkeapp/drp/register/getUserRole", {}),
]


def attempt(path, form):
    req = urllib.request.Request(BASE + path, data=urllib.parse.urlencode(form).encode(), method="POST")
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
    out.write(f"{path} {form}\n  -> {status} {text[:300]}\n")
    out.flush()


for path, form in cases:
    attempt(path, form)
    time.sleep(3)
out.close()
print("done")
