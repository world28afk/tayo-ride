import io
import json

data = json.load(io.open("proxypin_export_2026-12-04.har", encoding="utf-8"))
entries = data["log"]["entries"]
out = io.open("analysis/out/har_rest.txt", "w", encoding="utf-8")

for i, e in enumerate(entries):
    req = e["request"]
    url = req["url"]
    if "tbox.zontesmotor.com" not in url and "m.zontes.com" not in url:
        continue
    out.write("=" * 90 + "\n")
    out.write(f"[{i}] {req['method']} {url}\n")
    for h in req["headers"]:
        n = h["name"].lower()
        if n in ("x-token", "x-access-token", "authorization", "x-request-deviceid",
                 "x-request-devicemodel", "x-request-appversion", "content-type",
                 "operation-type", "sign", "ts", "appid", "did"):
            v = h["value"]
            if n in ("x-token", "x-access-token", "authorization") and len(v) > 40:
                v = v[:24] + "..." + v[-8:]
            out.write(f"  H {h['name']}: {v}\n")
    pd = req.get("postData", {}).get("text", "")
    if pd:
        out.write(f"  BODY: {pd[:300]}\n")
    resp = e.get("response", {})
    out.write(f"  STATUS {resp.get('status')}\n")
    txt = resp.get("content", {}).get("text", "")
    if txt and "json" in resp.get("content", {}).get("mimeType", ""):
        out.write(f"  RESP: {txt[:400]}\n")

out.close()
print("done")
