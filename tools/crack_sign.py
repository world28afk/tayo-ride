import base64
import hashlib
import io
import json

data = json.load(io.open("proxypin_export_2026-12-04.har".replace("proxipin", "proxypin"), encoding="utf-8"))
e = data["log"]["entries"][111]
body_text = e["request"]["postData"]["text"]
# HAR stores binary as latin-1 decoded text; recover raw bytes
raw = body_text.encode("latin-1", "ignore")
sign = None
ts = None
for h in e["request"]["headers"]:
    if h["name"].lower() == "sign":
        sign = h["value"]
    if h["name"].lower() == "ts":
        ts = h["value"]

print("sign", sign, "ts", ts, "body len", len(raw))

APPKEY = "ALIPUBF8E25C4190939_IOS"
OP = "com.tayo.msbox.login"

body_variants = {
    "raw-latin1": body_text,
    "hex": raw.hex(),
    "b64": base64.b64encode(raw).decode(),
    "b64url": base64.urlsafe_b64encode(raw).decode().rstrip("="),
}

prefixes = ["", "X-Mpaas-", "x-mpaas-", "Mpaas-"]
found = []

for bname, bval in body_variants.items():
    for p in prefixes:
        content = f"Operation-Type={OP}&{p}Request-Data={bval}&{p}Ts={ts}"
        cands = {
            "md5(content)": hashlib.md5(content.encode("latin-1", "ignore")).hexdigest(),
            "md5(content+key)": hashlib.md5((content + APPKEY).encode("latin-1", "ignore")).hexdigest(),
            "md5(key+content)": hashlib.md5((APPKEY + content).encode("latin-1", "ignore")).hexdigest(),
            "md5(content)&key": hashlib.md5((hashlib.md5(content.encode("latin-1", "ignore")).hexdigest() + APPKEY).encode()).hexdigest(),
        }
        for cname, val in cands.items():
            if val == sign:
                found.append((bname, p, cname, content[:120]))

print("matches", found)
