import io
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
out = io.open("analysis/out/login_fmt.txt", "w", encoding="utf-8")

base_uuid = uuid.uuid4()

formats = [
    ("upper-dash", str(base_uuid).upper()),
    ("lower-dash", str(base_uuid)),
    ("no-dash", base_uuid.hex),
    ("upper-nodash", base_uuid.hex.upper()),
]


def attempt(label, device):
    form = {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
            "brand": "209", "lang": "CH", "sys": "209"}
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("X-Request-DeviceId", device)
    req.add_header("X-Request-DeviceModel", "iPhone")
    req.add_header("X-Request-AppVersion", "1.67")
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            status, body, headers = r.status, r.read().decode("utf-8", "replace"), dict(r.headers)
    except urllib.error.HTTPError as e:
        status, body, headers = e.code, e.read().decode("utf-8", "replace"), dict(e.headers)
    except Exception as e:
        status, body, headers = "ERR", str(e), {}
    interesting = {k: v for k, v in headers.items() if k.lower() in
                   ("www-authenticate", "x-error", "x-request-id", "server", "content-type", "set-cookie")}
    out.write(f"{label:14s} -> {status} {body[:200]}\n   headers={interesting}\n")
    out.flush()


for label, device in formats:
    attempt(label, device)
    time.sleep(3)
out.close()
print("done")
