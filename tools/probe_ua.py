import time
import urllib.error
import urllib.parse
import urllib.request

BASES = [
    ("staging", "https://www.ifino.com:8081/zontespkeapp/api/auth/oauth2/token"),
]

UAS = [
    ("python-default", None),
    ("zontes-1.67", "升仕智能/1.67 (iPhone; iOS 17.0; Scale/3.00)"),
    ("tayoride-1.67", "TayoRide/1.67 (iPhone; iOS 17.0; Scale/3.00)"),
    ("tayoride-cfnet", "TayoRide/1.67 CFNetwork/1496.0.7 Darwin/23.5.0"),
    ("bare-1.67", "1.67"),
]


def attempt(url, ua):
    form = {
        "grant_type": "password",
        "usercode": "13800000000",
        "credential": "test123456",
        "brand": "209",
        "lang": "CH",
        "sys": "209",
    }
    req = urllib.request.Request(url, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u")
    if ua:
        req.add_header("User-Agent", ua)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read().decode("utf-8", "replace")[:220]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:220]
    except Exception as e:
        return "ERR", str(e)[:120]


for name, url in BASES:
    for label, ua in UAS:
        status, body = attempt(url, ua)
        print(f"{name}/{label:16s} -> {status} {body}")
        time.sleep(2)
