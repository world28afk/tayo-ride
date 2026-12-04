import time
import urllib.error
import urllib.parse
import urllib.request

URL = "https://tbox.zontesmotor.com/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"

BASE = {
    "grant_type": "password",
    "usercode": "13800000000",
    "credential": "test123456",
    "brand": "209",
    "lang": "CH",
    "sys": "209",
}

variants = [
    ("+client_id/secret", dict(BASE, client_id="tayo-cloud-drp-gateway", client_secret="2024@Tayo.")),
    ("+scope", dict(BASE, scope="all")),
    ("username/password", {"grant_type": "password", "username": "13800000000",
                           "password": "test123456", "brand": "209", "lang": "CH", "sys": "209"}),
    ("no basic", dict(BASE)),
    ("+client_id only", dict(BASE, client_id="tayo-cloud-drp-gateway")),
    ("sys=209 brand=ios type=ios", dict(BASE, brand="ios", type="ios")),
]


def attempt(form, basic=True):
    data = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(URL, data=data, method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    if basic:
        req.add_header("Authorization", BASIC)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return r.status, r.read().decode("utf-8", "replace")[:220]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:220]
    except Exception as e:
        return "ERR", str(e)[:120]


for label, form in variants:
    status, body = attempt(form, basic=(label != "no basic"))
    print(f"{label:30s} -> {status} {body}")
    time.sleep(0.3)
