import io
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
DEVICE = str(uuid.uuid4()).upper()
out = io.open("analysis/out/probe_iso.txt", "w", encoding="utf-8")


def attempt(headers):
    form = {"grant_type": "password", "usercode": "13800000000",
            "credential": "test123456", "brand": "209", "lang": "CH", "sys": "209"}
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read().decode("utf-8", "replace")[:200]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:200]
    except Exception as e:
        return "ERR", str(e)[:120]


variants = [
    ("deviceId only", {"X-Request-DeviceId": DEVICE}),
    ("deviceModel only", {"X-Request-DeviceModel": "iPhone"}),
    ("deviceId+model", {"X-Request-DeviceId": DEVICE, "X-Request-DeviceModel": "iPhone"}),
    ("deviceId+version", {"X-Request-DeviceId": DEVICE, "X-Request-AppVersion": "1.67"}),
]

for label, headers in variants:
    status, body = attempt(headers)
    out.write(f"{label:20s} -> {status} {body}\n")
    time.sleep(3)
out.close()
print("done")
