import hashlib
import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request

BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
DID = "aulkt2IFh3gDAHUeZdPCegeD"
out = io.open("analysis/out/did_test.txt", "w", encoding="utf-8")

HOSTS = {
    "tbox": "https://tbox.zontesmotor.com/zontespkeapp/api",
    "mzontes": "https://m.zontes.com/zontespkeapp/api",
}
md5pw = hashlib.md5(PASSWORD.encode()).hexdigest()


def post(base, path, form, headers=None, retries=2):
    for _ in range(retries):
        req = urllib.request.Request(base + path, data=urllib.parse.urlencode(form).encode(), method="POST")
        req.add_header("Content-Type", "application/x-www-form-urlencoded")
        req.add_header("Authorization", BASIC)
        req.add_header("X-Request-DeviceId", DID)
        req.add_header("X-Request-DeviceModel", "iPhone 17 Pro")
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


form = {"grant_type": "password", "usercode": ACCOUNT, "credential": md5pw,
        "sys": "209", "brand": "升仕", "lang": "CH"}

for name, base in HOSTS.items():
    s, b = post(base, "/auth/oauth2/token", form)
    out.write(f"[{name}] sys=209 did -> {s} {b[:260]}\n")
    out.flush()
    time.sleep(3)

# 用 HAR 里的真实 token 验证业务接口
har = dict(line.split("=", 1) for line in io.open("analysis/out/har_token.txt", encoding="utf-8").read().strip().split("\n"))
token = har["token"]
for name, base in HOSTS.items():
    s, b = post(base, "/pkeapp/motor/getMyMotorList", {}, {"X-Token": token})
    out.write(f"[{name}] HAR token getMyMotorList -> {s} {b[:300]}\n")
    time.sleep(3)
out.close()
print("done")
