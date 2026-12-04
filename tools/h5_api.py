import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
DEVICE = str(uuid.uuid4()).upper()
out = io.open("analysis/out/h5_api.txt", "w", encoding="utf-8")

HOSTS = {
    "m.zontes.com": "https://m.zontes.com/zontespkeapp/api",
    "tbox": "https://tbox.zontesmotor.com/zontespkeapp/api",
}


def call(base, path, form, headers=None, retries=3):
    for _ in range(retries):
        req = urllib.request.Request(base + path, data=urllib.parse.urlencode(form).encode(), method="POST")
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


s, b = call(HOSTS["tbox"], "/auth/oauth2/token", {
    "grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
    "sys": "212", "brand": "升仕", "lang": "CH"})
token = json.loads(b)["data"]["accessToken"] if s == 200 else None
out.write(f"login {s} token={bool(token)}\n")

for name, base in HOSTS.items():
    s2, b2 = call(base, "/pkeapp/motor/getMyMotorList", {}, {"X-Token": token})
    out.write(f"[{name}] getMyMotorList -> {s2} {b2[:500]}\n")
    time.sleep(3)
out.close()
print("done")
