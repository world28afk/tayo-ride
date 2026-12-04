import io
import time
import urllib.error
import urllib.request

token = io.open("analysis/out/har2_token.txt", encoding="utf-8").read().strip()
BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
PKE = "868508088585065"
out = io.open("analysis/out/msg_probe.txt", "w", encoding="utf-8")


def get(path):
    for _ in range(2):
        req = urllib.request.Request(BASE + path, method="GET")
        req.add_header("X-Token", token)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except Exception:
            time.sleep(3)
    return "ERR", ""


paths = [
    "/pkeapp/message/getNotice",
    "/pkeapp/message/getAlertMessage",
    "/pkeapp/message/getNotificationList?pageNum=1&pageSize=10",
    "/pkeapp/gx/pke/carData/pkeFaultJson",
    f"/pkeapp/gx/pke/carData/pkeFaultJson?pkeCode={PKE}",
]

for p in paths:
    s, b = get(p)
    out.write(f"{p} -> {s} {b[:600]}\n\n")
    time.sleep(2)
out.close()
print("done")
