import io
import time
import urllib.error
import urllib.parse
import urllib.request

URL = "https://www.ifino.com:8081/zontespkeapp/api/auth/oauth2/token"
BASIC = "Basic dGF5by1jbG91ZC1kcnAtZ2F0ZXdheToyMDI0QFRheW8u"
out = io.open("analysis/out/probe_sys.txt", "w", encoding="utf-8")

for sys_v in ["197", "167", "209", "210", "211", "300", "999", "1000", "2090", "2"]:
    form = {"grant_type": "password", "usercode": "13800000000",
            "credential": "test123456", "brand": "209", "lang": "CH", "sys": sys_v}
    req = urllib.request.Request(URL, data=urllib.parse.urlencode(form).encode(), method="POST")
    req.add_header("Content-Type", "application/x-www-form-urlencoded")
    req.add_header("Authorization", BASIC)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            status, body = r.status, r.read().decode("utf-8", "replace")[:200]
    except urllib.error.HTTPError as e:
        status, body = e.code, e.read().decode("utf-8", "replace")[:200]
    except Exception as e:
        status, body = "ERR", str(e)[:120]
    out.write(f"sys={sys_v:6s} -> {status} {body}\n")
    time.sleep(2)
out.close()
print("done")
