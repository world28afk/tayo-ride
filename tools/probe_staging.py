import io
import time
import urllib.error
import urllib.parse
import urllib.request

URL = "https://www.ifino.com:8081/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
out = io.open("analysis/out/probe_staging.txt", "w", encoding="utf-8")

cases = [
    ("brand=209", {"brand": "209", "sys": "209"}),
    ("brand=升仕", {"brand": "升仕", "sys": "209"}),
    ("brand=gx", {"brand": "gx", "sys": "209"}),
    ("no brand", {"sys": "209"}),
    ("+version=1.67", {"brand": "209", "sys": "209", "version": "1.67"}),
    ("+version=197", {"brand": "209", "sys": "209", "version": "197"}),
    ("+appVersion=1.67", {"brand": "209", "sys": "209", "appVersion": "1.67"}),
]


def attempt(extra):
    form = {"grant_type": "password", "usercode": "13800000000",
            "credential": "test123456", "lang": "CH"}
    form.update(extra)
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read().decode("utf-8", "replace")[:300]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:300]
    except Exception as e:
        return "ERR", str(e)[:150]


for label, extra in cases:
    status, body = attempt(extra)
    out.write(f"{label:22s} -> {status} {body}\n")
    time.sleep(2)
out.close()
print("done")
