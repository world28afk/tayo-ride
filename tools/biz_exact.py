import io
import json
import time
import urllib.error
import urllib.request

har = dict(line.split("=", 1) for line in io.open("analysis/out/har_token.txt", encoding="utf-8").read().strip().split("\n"))
token = har["token"]
out = io.open("analysis/out/biz_exact.txt", "w", encoding="utf-8")

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/pkeapp/motor/getMyMotorList?source=myList"


def attempt(label, headers, body=None):
    data = (body or "").encode()
    req = urllib.request.Request(URL, data=data, method="POST")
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
    ("exact app headers", {
        "accept": "*/*",
        "accept-language": "zh-Hans-CN;q=1",
        "accept-encoding": "gzip, deflate, br",
        "x-token": token,
        "user-agent": "sheng shi zhi neng/1.67 (iPhone; iOS 27.0; Scale/3.00)",
        "content-typ": "application/x-www-form-urlencoded",
    }),
    ("token+UA only", {
        "x-token": token,
        "user-agent": "sheng shi zhi neng/1.67 (iPhone; iOS 27.0; Scale/3.00)",
    }),
    ("token only", {"x-token": token}),
    ("token+basic", {
        "x-token": token,
        "Authorization": "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u",
    }),
]

for label, headers in cases:
    s, b = attempt(label, headers)
    out.write(f"{label:22s} -> {s} {b[:300]}\n")
    out.flush()
    time.sleep(2)
out.close()
print("done")
