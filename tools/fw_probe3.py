import io
import time
import urllib.error
import urllib.parse
import urllib.request

token = io.open("analysis/out/har2_token.txt", encoding="utf-8").read().strip()
BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
PKE = "868508088585065"
ITEM = "7602877-000101"
out = io.open("analysis/out/fw_probe3.txt", "w", encoding="utf-8")


def call(method, path, form=None):
    data = urllib.parse.urlencode(form or {}).encode() if method == "POST" else None
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("X-Token", token)
    if method == "POST":
        req.add_header("Content-Type", "application/x-www-form-urlencoded")
    for _ in range(2):
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except Exception:
            time.sleep(3)
    return "ERR", ""


cases = [
    ("POST", "/pkeapp/gx/pke/version/getFirmWareList/redis", {"pkeCode": PKE}),
    ("POST", "/pkeapp/gx/pke/version/getInstrumentList", {"firmware": "1", "itemCode": ITEM}),
    ("POST", "/pkeapp/gx/pke/version/getInstrumentList", {"firmware": "2", "itemCode": ITEM}),
    ("GET", "/pkeapp/gx/pke/version/getInstrumentList?firmware=2&itemCode=" + ITEM, None),
    ("GET", "/pkeapp/gx/pke/version/getInstrumentList?firmware=0&itemCode=" + ITEM, None),
]

for method, path, form in cases:
    s, b = call(method, path, form)
    out.write(f"{method} {path} {form} -> {s} {b[:300]}\n")
    out.flush()
    time.sleep(2)
out.close()
print("done")
