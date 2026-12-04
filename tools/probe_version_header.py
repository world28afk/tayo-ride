import io
import time
import urllib.error
import urllib.parse
import urllib.request

BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
URLS = {
    "prod": "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token",
    "stage": "https://www.ifino.com:8081/zontespkeapp/api/auth/oauth2/token",
}

out = io.open("analysis/out/probe_version_header.txt", "w", encoding="utf-8")

variants = [
    ("app-version=1.67", {"app-version": "1.67"}),
    ("app-version=1.67 + clientType", {"app-version": "1.67", "clientType": "iOS"}),
    ("app-version=1.67 + platformType=iOS", {"app-version": "1.67", "platformType": "iOS"}),
    ("app-version=197", {"app-version": "197"}),
]


def attempt(url, headers):
    form = {"grant_type": "password", "usercode": "13800000000",
            "credential": "test123456", "brand": "209", "lang": "CH", "sys": "209"}
    req = urllib.request.Request(url, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read().decode("utf-8", "replace")[:250]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:250]
    except Exception as e:
        return "ERR", str(e)[:120]


for name, url in URLS.items():
    for label, headers in variants:
        status, body = attempt(url, headers)
        out.write(f"{name:5s} {label:32s} -> {status} {body}\n")
        time.sleep(2)
out.close()
print("done")
