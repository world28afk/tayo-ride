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
out = io.open("analysis/out/token_hdr.txt", "w", encoding="utf-8")


def call(path, form, headers, retries=3):
    for _ in range(retries):
        req = urllib.request.Request(BASE + path, data=urllib.parse.urlencode(form).encode(), method="POST")
        req.add_header("Content-Type", "application/x-www-form-urlencoded")
        req.add_header("Authorization", BASIC)
        req.add_header("X-Request-DeviceId", DEVICE)
        req.add_header("X-Request-DeviceModel", "iPhone")
        req.add_header("X-Request-AppVersion", "1.67")
        for k, v in headers.items():
            req.add_header(k, v)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except Exception:
            time.sleep(5)
    return "ERR", ""


status, body = call("/auth/oauth2/token", {
    "grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
    "sys": "212", "brand": "升仕", "lang": "CH"}, {})
token = json.loads(body)["data"]["accessToken"] if status == 200 else None
out.write(f"login {status} token={bool(token)}\n")

variants = [
    ("X-Token", {"X-Token": token}),
    ("X-Access-Token", {"X-Access-Token": token}),
    ("Bearer", {"Authorization": "Bearer " + token}),
    ("X-Token + Bearer", {"X-Token": token, "Authorization": "Bearer " + token}),
    ("access_token param", {}),
]

for label, headers in variants:
    form = {}
    if label == "access_token param":
        form = {"access_token": token}
    s, b = call("/pkeapp/motor/getMyMotorList", form, headers)
    out.write(f"{label:20s} -> {s} {b[:300]}\n")
    out.flush()
    time.sleep(3)
out.close()
print("done")
