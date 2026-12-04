import hashlib
import io
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
MAGI_BASIC = "Basic bWFnaS1jbGllbnQtdWFjLWlvczptYWdpQ2xpZW50U2VjcmV0"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
out = io.open("analysis/out/magi_test.txt", "w", encoding="utf-8")


def attempt(label, path, form, headers):
    req = urllib.request.Request(BASE + path, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        return "ERR", str(e)


H = {"Authorization": MAGI_BASIC, "app-version": "1.67", "clientType": "iOS", "deviceId": "aulkt2IFh3gDAHUeZdPCegeD"}

cases = [
    ("form username/password", "/uac/auth/mobile/form",
     {"username": ACCOUNT, "password": PASSWORD}, H),
    ("form usercode/credential", "/uac/auth/mobile/form",
     {"usercode": ACCOUNT, "credential": PASSWORD}, H),
    ("form mobile/password", "/uac/auth/mobile/form",
     {"mobile": ACCOUNT, "password": PASSWORD}, H),
    ("form grant_type", "/uac/auth/mobile/form",
     {"grant_type": "password", "username": ACCOUNT, "password": PASSWORD, "platformType": "iOS"}, H),
]

for label, path, form, headers in cases:
    s, b = attempt(label, path, form, headers)
    out.write(f"{label:26s} -> {s} {b[:240]}\n")
    out.flush()
    time.sleep(3)
out.close()
print("done")
