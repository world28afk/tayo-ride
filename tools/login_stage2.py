import hashlib
import io
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
DEVICE = str(uuid.uuid4()).upper()
out = io.open("analysis/out/login_stage2.txt", "w", encoding="utf-8")

URLS = [
    ("prod", "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"),
    ("stage", "https://www.ifino.com:8081/zontespkeapp/api/auth/oauth2/token"),
]


def attempt(url, label, form):
    req = urllib.request.Request(url, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("X-Request-DeviceId", DEVICE)
    req.add_header("X-Request-DeviceModel", "iPhone")
    req.add_header("X-Request-AppVersion", "1.67")
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            status, text = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        status, text = e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        status, text = "ERR", str(e)
    out.write(f"{label:28s} -> {status} {text[:300]}\n")
    out.flush()


md5 = hashlib.md5(PASSWORD.encode()).hexdigest()

for name, url in URLS:
    out.write(f"== {name} ==\n")
    attempt(url, "md5 password", {"grant_type": "password", "usercode": ACCOUNT,
                                  "credential": md5, "brand": "209", "lang": "CH", "sys": "209"})
    time.sleep(3)
    attempt(url, "plain password", {"grant_type": "password", "usercode": ACCOUNT,
                                    "credential": PASSWORD, "brand": "209", "lang": "CH", "sys": "209"})
    time.sleep(3)
    attempt(url, "empty body", {})
    time.sleep(3)
out.close()
print("done")
