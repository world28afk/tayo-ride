import io
import json
import time
import urllib.error
import urllib.request

har = dict(line.split("=", 1) for line in io.open("analysis/out/har_token.txt", encoding="utf-8").read().strip().split("\n"))
token = har["token"]
BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
out = io.open("analysis/out/fw_get.txt", "w", encoding="utf-8")

PKE = "868508088585065"
ITEM = "7602877-000101"

paths = [
    f"/pkeapp/gx/pke/version/getFirmWareHistory?pkeCode={PKE}",
    f"/pkeapp/gx/pke/version/getFirmWareList/redis?pkeCode={PKE}",
    f"/pkeapp/gx/pke/version/getInstrumentList?itemCode={ITEM}",
    f"/pkeapp/gx/pke/carData/getHomeData?pkeCode={PKE}",
]


def get(path):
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


for p in paths:
    s, b = get(p)
    out.write(f"{p} -> {s} {b[:400]}\n")
    out.flush()
    time.sleep(2)
out.close()
print("done")
