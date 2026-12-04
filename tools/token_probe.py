import base64
import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
DEVICE = str(uuid.uuid4()).upper()
out = io.open("analysis/out/token_probe.txt", "w", encoding="utf-8")


def call(path, form, headers=None, retries=3):
    for _ in range(retries):
        req = urllib.request.Request(BASE + path, data=urllib.parse.urlencode(form).encode(), method="POST")
        req.add_header("Content-Type", "application/x-www-form-urlencoded")
        req.add_header("Authorization", BASIC)
        req.add_header("X-Request-DeviceId", DEVICE)
        req.add_header("X-Request-DeviceModel", "iPhone")
        req.add_header("X-Request-AppVersion", "1.67")
        for k, v in (headers or {}).items():
            req.add_header(k, v)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except Exception:
            time.sleep(5)
    return "ERR", ""


s, b = call("/auth/oauth2/token", {"grant_type": "password", "usercode": ACCOUNT,
                                   "credential": PASSWORD, "sys": "212", "brand": "升仕", "lang": "CH"})
data = json.loads(b)["data"]
token = data["accessToken"]
out.write(f"login {s}\n")
out.write("login data keys: " + str(list(data.keys())) + "\n")
out.write("login data: " + json.dumps({k: v for k, v in data.items() if k != "accessToken"}, ensure_ascii=False)[:600] + "\n")

parts = token.split(".")
for i, part in enumerate(parts[:2]):
    pad = part + "=" * (-len(part) % 4)
    try:
        out.write(f"jwt[{i}]: " + base64.urlsafe_b64decode(pad).decode("utf-8", "replace") + "\n")
    except Exception as e:
        out.write(f"jwt[{i}] decode err {e}\n")

hdr = {"X-Token": token}
for path, form in [
    ("/pkeapp/drp/register/getUserRole", {}),
    ("/pkeapp/gx/pke/loginInfo/isDifferentDevice", {"deviceMac": DEVICE}),
    ("/pkeapp/gx/pke/carData/getUserCenterData", {}),
    ("/pkeapp/motor/getMyMotorList", {"usercode": ACCOUNT}),
]:
    s2, b2 = call(path, form, hdr)
    out.write(f"{path} -> {s2} {b2[:400]}\n")
    time.sleep(3)
out.close()
print("done")
