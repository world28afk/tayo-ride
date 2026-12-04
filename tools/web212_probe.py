import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request

ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
out = io.open("analysis/out/web212_probe.txt", "w", encoding="utf-8")

HOSTS = {
    "tbox": "https://tbox.zontesmotor.com/zontespkeapp/api",
    "mz": "https://m.zontes.com/zontespkeapp/api",
}


def login(base):
    req = urllib.request.Request(base + "/auth/oauth2/token",
                                 data=urllib.parse.urlencode({
                                     "grant_type": "password", "usercode": ACCOUNT,
                                     "credential": PASSWORD, "sys": "212",
                                     "brand": "升仕", "lang": "CH"}).encode(),
                                 method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.loads(r.read().decode())["data"]["accessToken"]
    except Exception as e:
        out.write(f"login {base} failed {e}\n")
        return None


def get(base, path, token):
    req = urllib.request.Request(base + path, method="GET")
    req.add_header("X-Token", token)
    req.add_header("accept", "*/*")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


for name, base in HOSTS.items():
    token = login(base)
    out.write(f"[{name}] token={bool(token)}\n")
    if not token:
        continue
    for path in ["/ma/service/info",
                 "/pkeapp/motor/getMyMotorList?source=myList",
                 "/pkeapp/gx/pke/carData/getHomeData?pkeCode=868508088585065"]:
        s, b = get(base, path, token)
        out.write(f"  {path} -> {s} {b[:220]}\n")
        time.sleep(2)
out.close()
print("done")
