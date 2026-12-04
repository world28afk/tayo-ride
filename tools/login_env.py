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
DEVICE = str(uuid.uuid4()).upper()
out = io.open("analysis/out/login_env.txt", "w", encoding="utf-8")

BASE = {"grant_type": "password", "usercode": ACCOUNT, "credential": PASSWORD,
        "brand": "209", "lang": "CH", "sys": "209"}


def attempt(label, form, basic=True, ctype="application/x-www-form-urlencoded"):
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", ctype)
    if basic:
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
    out.write(f"{label:34s} -> {status} {text[:220]}\n")
    out.flush()


attempt("+client_id/secret", dict(BASE, client_id="tayo-cloud-drp-gateway", client_secret="2024@Tayo."))
time.sleep(3)
attempt("no basic + client creds", dict(BASE, client_id="tayo-cloud-drp-gateway", client_secret="2024@Tayo."), basic=False)
time.sleep(3)
attempt("username/password", {"grant_type": "password", "username": ACCOUNT, "password": PASSWORD,
                              "brand": "209", "lang": "CH", "sys": "209"})
time.sleep(3)
attempt("charset utf-8", BASE, ctype="application/x-www-form-urlencoded; charset=UTF-8")
time.sleep(3)
attempt("scope=all", dict(BASE, scope="all"))
out.close()
print("done")
