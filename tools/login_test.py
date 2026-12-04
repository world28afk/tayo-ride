import hashlib
import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
DEVICE = str(uuid.uuid4()).upper()

out = io.open("analysis/out/login_test.txt", "w", encoding="utf-8")


def attempt(label, extra_form=None, extra_headers=None, basic=True):
    form = {
        "grant_type": "password",
        "usercode": ACCOUNT,
        "credential": PASSWORD,
        "brand": "209",
        "lang": "CH",
        "sys": "209",
    }
    if extra_form:
        form.update(extra_form)
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    if basic:
        req.add_header("Authorization", BASIC)
    headers = {
        "X-Request-DeviceId": DEVICE,
        "X-Request-DeviceModel": "iPhone",
        "X-Request-AppVersion": "1.67",
    }
    if extra_headers:
        headers.update(extra_headers)
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            status, body = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        status, body = e.code, e.read().decode("utf-8", "replace")
    except Exception as e:
        status, body = "ERR", str(e)
    out.write(f"{label}\n  -> {status} {body[:400]}\n")
    out.flush()
    return status, body


attempt("A. 当前实现（明文密码 + 设备头）")
time.sleep(3)
attempt("B. credential = md5(password)", {"credential": hashlib.md5(PASSWORD.encode()).hexdigest()})
time.sleep(3)
attempt("C. credential = sha1(password)", {"credential": hashlib.sha1(PASSWORD.encode()).hexdigest()})
out.close()
print("done")
