import io
import json
import time
import urllib.error
import urllib.request

token = io.open("analysis/out/har2_token.txt", encoding="utf-8").read().strip()
BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
PKE = "868508088585065"
out = io.open("analysis/out/fault_probe2.txt", "w", encoding="utf-8")


def call(path, obj):
    data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(BASE + path, data=data, method="POST")
    req.add_header("X-Token", token)
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


for obj in [{"pkeCode": PKE}, {"carCode": PKE}, {}]:
    s, b = call("/pkeapp/gx/pke/carData/pkeFaultJson", obj)
    out.write(f"{obj} -> {s} {b[:900]}\n\n")
    time.sleep(2)
out.close()
print("done")
