import io
import time
import urllib.error
import urllib.parse
import urllib.request

token = io.open("analysis/out/har2_token.txt", encoding="utf-8").read().strip()
BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
out = io.open("analysis/out/cancel_probe.txt", "w", encoding="utf-8")


def call(method, path, form=None):
    data = urllib.parse.urlencode(form or {}).encode() if method == "POST" else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Token", token)
    if method == "POST":
        req.add_header("Content-Type", "application/x-www-form-urlencoded")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


tests = [
    ("POST", "/pkeapp/gx/pke/authorization/cancelAuthorization/99999999", {}),
    ("GET", "/pkeapp/gx/pke/authorization/cancelAuthorization/99999999", None),
    ("POST", "/pkeapp/gx/pke/authorization/cancelAuthorization/99999999", {"confirmPwd": "x"}),
]

for method, path, form in tests:
    s, b = call(method, path, form)
    out.write(f"{method} {path} {form} -> {s} {b[:260]}\n")
    time.sleep(2)
out.close()
print("done")
