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

steps = [
    ("only sys", {"sys": "209"}),
    ("sys+grant_type", {"sys": "209", "grant_type": "password"}),
    ("sys+grant+user", {"sys": "209", "grant_type": "password", "usercode": "13800000000"}),
    ("sys+grant+user+cred", {"sys": "209", "grant_type": "password",
                             "usercode": "13800000000", "credential": "test123456"}),
    ("+brand", {"sys": "209", "grant_type": "password", "usercode": "13800000000",
                "credential": "test123456", "brand": "209"}),
    ("full (no lang)", {"sys": "209", "grant_type": "password", "usercode": "13800000000",
                        "credential": "test123456", "brand": "209"}),
    ("full", BASE),
    ("full w/o brand", {k: v for k, v in BASE.items() if k != "brand"}),
    ("full w/o credential", {k: v for k, v in BASE.items() if k != "credential"}),
    ("full w/o usercode", {k: v for k, v in BASE.items() if k != "usercode"}),
]


def attempt(form):
    data = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(URL, data=data, method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return r.status, r.read().decode("utf-8", "replace")[:220]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:220]
    except Exception as e:
        return "ERR", str(e)[:120]


for label, form in steps:
    status, body = attempt(form)
    print(f"{label:20s} -> {status} {body}")
    time.sleep(0.3)
