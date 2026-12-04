import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
out = io.open("analysis/out/web_token_get.txt", "w", encoding="utf-8")


def login():
    req = urllib.request.Request(BASE + "/auth/oauth2/token",
                                 data=urllib.parse.urlencode({
                                     "grant_type": "password", "usercode": ACCOUNT,
                                     "credential": PASSWORD, "sys": "212",
                                     "brand": "升仕", "lang": "CH"}).encode(),
                                 method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read().decode())["data"]["accessToken"]


def get(path, token):
    req = urllib.request.Request(BASE + path, method="GET")
    req.add_header("X-Token", token)
    req.add_header("accept", "*/*")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


token = login()
out.write(f"token len {len(token)}\n")
for path in ["/pkeapp/motor/getMyMotorList?source=myList",
             "/pkeapp/gx/pke/carData/getHomeData",
             "/pkeapp/message/getNotice"]:
    s, b = get(path, token)
    out.write(f"{path} -> {s} {b[:300]}\n")
    out.flush()
    time.sleep(2)
out.close()
print("done")
