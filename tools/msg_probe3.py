import io
import json
import time
import urllib.error
import urllib.request

token = io.open("analysis/out/har2_token.txt", encoding="utf-8").read().strip()
BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
out = io.open("analysis/out/msg_probe3.txt", "w", encoding="utf-8")


def get(path):
    req = urllib.request.Request(BASE + path, method="GET")
    req.add_header("X-Token", token)
    req.add_header("X-Request-AppVersion", "1.67")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


paths = [
    "/pkeapp/message/getNotificationList/1/20",
    "/pkeapp/message/getAlarmRecordList/1/20",
    "/pkeapp/message/getNotice",
]
for p in paths:
    s, b = get(p)
    out.write(f"{p} -> {s}\n{b[:3000]}\n\n")
    time.sleep(2)
out.close()
print("done")
