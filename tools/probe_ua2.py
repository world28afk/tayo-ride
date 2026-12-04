import io
import time
import urllib.error
import urllib.parse
import urllib.request

URL = "https://www.ifino.com:8081/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
out = io.open("analysis/out/probe_ua2.txt", "w", encoding="utf-8")


def latin1(ua: str) -> str:
    return ua.encode("utf-8").decode("latin-1")


UAS = [
    ("cn-1.67-scale", "升仕智能/1.67 (iPhone; iOS 17.0; Scale/3.00)"),
    ("cn-1.67-cfnet", "升仕智能/1.67 CFNetwork/1496.0.7 Darwin/23.5.0"),
    ("cn-197", "升仕智能/197 (iPhone; iOS 17.0; Scale/3.00)"),
    ("pct", "%E5%8D%87%E4%BB%95%E6%99%BA%E8%83%BD/1.67"),
    ("com.tayo.msbox", "com.tayo.msbox/1.67 (iPhone; iOS 17.0; Scale/3.00)"),
    ("Zontes", "Zontes/1.67 (iPhone; iOS 17.0; Scale/3.00)"),
    ("shengshi", "shengshi/1.67 (iPhone; iOS 17.0; Scale/3.00)"),
]


def attempt(ua):
    form = {"grant_type": "password", "usercode": "13800000000",
            "credential": "test123456", "brand": "209", "lang": "CH", "sys": "209"}
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    req.add_header("User-Agent", latin1(ua))
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, r.read().decode("utf-8", "replace")[:300]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")[:300]
    except Exception as e:
        return "ERR", str(e)[:150]


for label, ua in UAS:
    status, body = attempt(ua)
    out.write(f"{label:16s} -> {status} {body}\n")
    time.sleep(2)
out.close()
print("done")
