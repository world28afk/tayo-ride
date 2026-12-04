import io
import json

data = json.load(io.open("proxypin_export_2026-12-04.har", encoding="utf-8"))
e = data["log"]["entries"][111]
req = e["request"]
print("URL:", req["url"])
print("METHOD:", req["method"])
for h in req["headers"]:
    print("H", h["name"], "=", ascii(h["value"])[:400])
pd = req.get("postData", {})
print("MIME:", pd.get("mimeType"))
print("BODY:", ascii(pd.get("text", ""))[:4000])
resp = e["response"]
print("STATUS:", resp.get("status"))
print("RESP:", ascii(resp.get("content", {}).get("text", ""))[:2000])
