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
out = io.open("analysis/out/biz_hdr2.txt", "w", encoding="utf-8")


def call(path, form, headers=None, retries=2):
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
            time.sleep(4)
    return "ERR", ""


s, b = call("/auth/oauth2/token", {"grant_type": "password", "usercode": ACCOUNT,
                                   "credential": PASSWORD, "sys": "212", "brand": "升仕", "lang": "CH"})
token = json.loads(b)["data"]["accessToken"] if s == 200 else None
out.write(f"login {s} token={bool(token)}\n")

variants = [
    ("X-Token+X-Access-Token", {"X-Token": token, "X-Access-Token": token}),
    ("X-Token+X-Request-Sys", {"X-Token": token, "X-Request-Sys": "212"}),
    ("X-Token+X-User-Type", {"X-Token": token, "X-User-Type": "3"}),
    ("X-Token+usercode hdr", {"X-Token": token, "usercode": ACCOUNT}),
]

for label, headers in variants:
    s2, b2 = call("/pkeapp/motor/getMyMotorList", {}, headers)
    out.write(f"{label:26s} -> {s2} {b2[:240]}\n")
    out.flush()
    time.sleep(3)
out.close()
print("done")
