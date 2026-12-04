import io
import time
import urllib.error
import urllib.parse
import urllib.request

token = io.open("analysis/out/har2_token.txt", encoding="utf-8").read().strip()
BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
PKE = "868508088585065"
out = io.open("analysis/out/fault_probe.txt", "w", encoding="utf-8")


def call(path, form):
    data = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(BASE + path, data=data, method="POST")
    req.add_header("X-Token", token)
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


for form in [{"pkeCode": PKE}, {"carCode": PKE}, {}]:
    s, b = call("/pkeapp/gx/pke/carData/pkeFaultJson", form)
    out.write(f"{form} -> {s} {b[:800]}\n\n")
    time.sleep(2)
out.close()
print("done")
