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
out = io.open("analysis/out/token_check.txt", "w", encoding="utf-8")


def post(path, form, token=None, retries=3):
    last = None
    for _ in range(retries):
        req = urllib.request.Request(BASE + path, data=urllib.parse.urlencode(form).encode(), method="POST")
        req.add_header("Content-Type", "application/x-www-form-urlencoded")
        req.add_header("Authorization", BASIC)
        req.add_header("X-Request-DeviceId", DEVICE)
        req.add_header("X-Request-DeviceModel", "iPhone")
        req.add_header("X-Request-AppVersion", "1.67")
        if token:
            req.add_header("X-Token", token)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except Exception as e:
            last = str(e)
            time.sleep(5)
    return "ERR", last


status, body = post("/auth/oauth2/token", {
    "grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
    "sys": "212", "brand": "升仕", "lang": "CH"
})
out.write(f"login -> {status}\n{body[:400]}\n\n")
token = None
if status == 200:
    try:
        token = json.loads(body)["data"]["accessToken"]
    except Exception:
        token = None
    out.write(f"token len={len(token) if token else 0}\n\n")

    if token:
        for path, form in [
            ("/pkeapp/motor/getMyMotorList", {}),
            ("/pkeapp/gx/pke/carData/getHomeData", {}),
        ]:
            s2, b2 = post(path, form, token=token)
            out.write(f"{path} -> {s2}\n{b2[:800]}\n\n")
            time.sleep(3)
out.close()
print("done")
