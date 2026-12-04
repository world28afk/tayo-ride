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
out = io.open("analysis/out/scope_test.txt", "w", encoding="utf-8")

BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"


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


base = {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
        "sys": "212", "brand": "升仕", "lang": "CH"}

variants = [
    ("scope=all", dict(base, scope="all")),
    ("scope=pke", dict(base, scope="pke")),
    ("scope=openid", dict(base, scope="openid")),
    ("client_id", dict(base, client_id="tayo-cloud-drp-gateway")),
]

for label, form in variants:
    s, b = call("/auth/oauth2/token", form)
    scopes = ""
    try:
        data = json.loads(b)["data"]
        tok = data["accessToken"]
        import base64
        payload = tok.split(".")[1]
        payload += "=" * (-len(payload) % 4)
        scopes = base64.urlsafe_b64decode(payload).decode("utf-8", "replace")
    except Exception as e:
        scopes = b[:200]
    out.write(f"{label:14s} -> {s} {scopes[:300]}\n")
    out.flush()
    time.sleep(3)

# org endpoint
for sys_v in ["212", "209"]:
    form = {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
            "sys": sys_v, "brand": "升仕", "lang": "CH"}
    s, b = call("/tayo-cloud-auth-org/oauth2/token", form)
    out.write(f"org sys={sys_v} -> {s} {b[:300]}\n")
    time.sleep(3)
out.close()
print("done")
