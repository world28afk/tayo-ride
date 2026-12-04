import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request

token = io.open("analysis/out/har2_token.txt", encoding="utf-8").read().strip()
out = io.open("analysis/out/legacy_auth.txt", "w", encoding="utf-8")

BASE = "https://m.zontes.com/BoxAppT/ashx/UserCenter/Authorization.ashx"


def call(params):
    url = BASE + "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, method="GET")
    req.add_header("ACCESSTOKEN", token)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


for params in [
    {"method": "cancleAuth", "id": "99999999", "confirmPwd": "x"},
    {"method": "getAuthList"},
]:
    s, b = call(params)
    out.write(f"{params} -> {s} {b[:400]}\n")
    time.sleep(2)
out.close()
print("done")
