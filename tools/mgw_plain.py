import hashlib
import io
import json
import time
import urllib.error
import urllib.request
import uuid

URL = "https://mgw.mpaas.cn-hangzhou.aliyuncs.com/mgw.htm"
ACCOUNT = "17686931889"
PASSWORD = "qazxswqwe123."
DID = "aulkt2IFh3gDAHUeZdPCegeD"
out = io.open("analysis/out/mgw_plain.txt", "w", encoding="utf-8")

payload = {
    "usercode": ACCOUNT,
    "password": hashlib.md5(PASSWORD.encode()).hexdigest(),
    "grant_type": "password",
    "lang": "CH",
    "sys": 209,
    "brand": "升仕",
    "deviceSign": "01:" + hashlib.md5((DID + "iPhone 17 Pro" + "1.67").encode()).hexdigest(),
}
body = json.dumps(payload, ensure_ascii=False).encode("utf-8")

base_headers = {
    "Content-Type": "application/json",
    "operation-type": "com.tayo.msbox.login",
    "appid": "ALIPUBF8E25C4190939",
    "workspaceid": "dev",
    "did": DID,
    "uuid": str(uuid.uuid4()).upper(),
    "ts": "Q8/pHHj",
    "productid": "ALIPUBF8E25C4190939_IOS",
    "productversion": "10.2.3.1",
    "platform": "IOS",
    "x-request-appversion": "1.67",
    "x-request-deviceid": DID,
    "x-request-devicemodel": "iPhone 17 Pro",
    "priority": "u=3, i",
    "accept": "*/*",
    "user-agent": "%E5%8D%87%E4%BB%95%E6%99%BA%E8%83%BD/197 CFNetwork/3896.100.1.2.1 Darwin/27.0.0",
}


def attempt(label, extra):
    headers = dict(base_headers)
    headers.update(extra)
    req = urllib.request.Request(URL, data=body, method="POST")
    for k, v in headers.items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read()[:400]
    except urllib.error.HTTPError as e:
        return e.code, e.read()[:400]
    except Exception as e:
        return "ERR", str(e).encode()


cases = [
    ("plain, no sign", {}),
    ("plain, dummy sign", {"sign": "0" * 32}),
    ("plain, md5(body)", {"sign": hashlib.md5(body).hexdigest()}),
]

for label, extra in cases:
    s, b = attempt(label, extra)
    out.write(f"{label} -> {s} {b!r}\n")
    out.flush()
    time.sleep(3)
out.close()
print("done")
