import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request

ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
out = io.open("analysis/out/ma_test.txt", "w", encoding="utf-8")

BASE = "https://m.zontes.com/zontespkeapp/api"


def login():
    for _ in range(3):
        req = urllib.request.Request(BASE + "/auth/oauth2/token",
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
            out.write(f"login retry: {e}\n")
            time.sleep(4)
    return None


def get(path, token):
    for _ in range(3):
        req = urllib.request.Request(BASE + path, method="GET")
        req.add_header("X-Token", token)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except Exception as e:
            time.sleep(4)
    return "ERR", ""


token = login()
out.write(f"token={bool(token)}\n")
if token:
    for p in ["/ma/service/info", "/ma/sh/DRPShopComments/pageByCityCode/1/10"]:
        s, b = get(p, token)
        out.write(f"{p} -> {s} {b[:300]}\n")
        time.sleep(2)
out.close()
print("done")
