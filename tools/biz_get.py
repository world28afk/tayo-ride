import io
import json
import time
import urllib.error
import urllib.request

har = dict(line.split("=", 1) for line in io.open("analysis/out/har_token.txt", encoding="utf-8").read().strip().split("\n"))
token = har["token"]
out = io.open("analysis/out/biz_get.txt", "w", encoding="utf-8")

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/pkeapp/motor/getMyMotorList?source=myList"


def attempt(label, headers):
    req = urllib.request.Request(URL, method="GET")
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


cases = [
    ("GET exact", {
        "accept": "*/*",
        "accept-language": "zh-Hans-CN;q=1",
        "x-token": token,
        "user-agent": "sheng shi zhi neng/1.67 (iPhone; iOS 27.0; Scale/3.00)",
    }),
    ("GET token only", {"x-token": token}),
]

for label, headers in cases:
    s, b = attempt(label, headers)
    out.write(f"{label:16s} -> {s} {b[:400]}\n")
    out.flush()
    time.sleep(2)
out.close()
print("done")
