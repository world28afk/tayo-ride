import io
import time
import urllib.error
import urllib.parse
import urllib.request

out = io.open("analysis/out/mgw_probe.txt", "w", encoding="utf-8")

CANDIDATES = [
    "https://tbox.zontesmotor.com/mgw.htm",
    "https://tbox.zontesmotor.com/zontespkeapp/mgw.htm",
    "https://m.zontes.com/mgw.htm",
    "https://m.zontes.com/zontespkeapp/mgw.htm",
    "https://tbox.zontesmotor.com/mobilegw/mgw.htm",
]

form = {
    "operationType": "com.tayo.msbox.login",
    "requestData": "{}",
    "ts": "1",
}


def attempt(url):
    req = urllib.request.Request(url, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Operation-Type", "com.tayo.msbox.login")
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read().decode("utf-8", "replace")[:300]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:300]
    except Exception as e:
        return "ERR", str(e)[:150]


for url in CANDIDATES:
    s, b = attempt(url)
    out.write(f"{url} -> {s} {b}\n")
    out.flush()
    time.sleep(2)
out.close()
print("done")
