import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request

token = io.open("analysis/out/har2_token.txt", encoding="utf-8").read().strip()
BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
out = io.open("analysis/out/auth_probe.txt", "w", encoding="utf-8")


def call(method, path, form=None, json_body=None):
    data = None
    headers = {"X-Token": token}
    if json_body is not None:
        data = json.dumps(json_body, ensure_ascii=False).encode()
        headers["Content-Type"] = "application/json"
    elif form is not None:
        data = urllib.parse.urlencode(form).encode()
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    req = urllib.request.Request(BASE + path, data=data, method=method)
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


tests = [
    ("GET", "/pkeapp/gx/pke/authorization/getList", None, None),
    ("POST", "/pkeapp/gx/pke/authorization/cancelAuthorization", {"authId": "25548"}, None),
    ("POST", "/pkeapp/gx/pke/authorization/cancelAuthorization", None, {"authId": "25548"}),
    ("GET", "/pkeapp/gx/pke/authorization/cancelAuthorization?authId=25548", None, None),
    ("POST", "/pkeapp/gx/pke/authorization/addAuthorization", {"carId": "349528", "phoneCode": "13800000000"}, None),
    ("POST", "/pkeapp/gx/pke/authorization/addAuthorization", None, {"carId": "349528", "phoneCode": "13800000000"}),
]

for method, path, form, jb in tests:
    s, b = call(method, path, form, jb)
    out.write(f"{method} {path} form={form} json={jb} -> {s} {b[:240]}\n")
    out.flush()
    time.sleep(2)
out.close()
print("done")
