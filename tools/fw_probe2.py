import io
import json
import time
import urllib.error
import urllib.request
from urllib.parse import urlparse

path = "proxypin_export_2026-12-04(1).har"
data = json.load(io.open(path, encoding="utf-8"))
entries = data["log"]["entries"]

token = None
for e in entries:
    for h in e["request"]["headers"]:
        if h["name"].lower() == "x-token" and h["value"].startswith("eyJ"):
            token = h["value"]
            break
    if token:
        break

print("token len", len(token) if token else None)
io.open("analysis/out/har2_token.txt", "w", encoding="utf-8").write(token or "")

BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
PKE = "868508088585065"
ITEM = "7602877-000101"
out = io.open("analysis/out/fw_probe2.txt", "w", encoding="utf-8")

paths = [
    f"/pkeapp/gx/pke/version/getFirmWareList/redis?pkeCode={PKE}",
    f"/pkeapp/gx/pke/version/getFirmWareHistory?pkeCode={PKE}",
    f"/pkeapp/gx/pke/version/getFirmwareByID?firmwareID=1",
    f"/pkeapp/gx/pke/version/getInstrumentList?firmware=1&itemCode={ITEM}",
    f"/pkeapp/gx/pke/version/getInstrumentList?firmware=1&itemCode={ITEM}&pkeCode={PKE}",
    f"/pkeapp/gx/pke/version/getFirmWareList?pkeCode={PKE}",
]


def get(p):
    for _ in range(2):
        req = urllib.request.Request(BASE + p, method="GET")
        req.add_header("X-Token", token)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except Exception as e:
            time.sleep(3)
    return "ERR", ""


for p in paths:
    s, b = get(p)
    out.write(f"{p} -> {s} {b[:300]}\n")
    out.flush()
    time.sleep(2)
out.close()
print("done")
