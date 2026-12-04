import base64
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
out = io.open("analysis/out/sys_scope.txt", "w", encoding="utf-8")


def attempt(sys_v):
    form = {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
            "sys": sys_v, "brand": "升仕", "lang": "CH"}
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("X-Request-DeviceId", DEVICE)
    req.add_header("X-Request-DeviceModel", "iPhone")
    req.add_header("X-Request-AppVersion", "1.67")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


for v in [str(x) for x in range(200, 216)] + ["211", "213", "214", "215"]:
    s, b = attempt(v)
    scope = ""
    try:
        data = json.loads(b)["data"]
        tok = data["accessToken"]
        p = tok.split(".")[1]
        p += "=" * (-len(p) % 4)
        payload = json.loads(base64.urlsafe_b64decode(p))
        scope = f"scope={payload.get('scope')} userType={data.get('user', {}).get('userType')}"
    except Exception:
        scope = b[:120]
    out.write(f"sys={v:4s} -> {s} {scope}\n")
    out.flush()
    time.sleep(2.5)
out.close()
print("done")
