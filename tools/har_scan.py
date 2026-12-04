import io
import json
import sys

path = "proxypin_export_2026-12-04.har"
data = json.load(io.open(path, encoding="utf-8"))
entries = data["log"]["entries"]
print("entries", len(entries))

for i, e in enumerate(entries):
    req = e["request"]
    url = req["url"]
    if "oauth2/token" in url or "mgw" in url or "/auth/" in url:
        print("=" * 80)
        print(i, req["method"], url)
        for h in req["headers"]:
            name = h["name"].lower()
            if name in ("content-type", "authorization", "operation-type", "x-mpaas-sign",
                        "x-mpaas-timestamp", "x-mpaas-miniwua", "x-mpaas-ca", "x-request-data",
                        "x-request-ts", "user-agent", "x-request-deviceid", "x-request-devicemodel",
                        "x-request-appversion", "x-token", "x-access-token"):
                print("  H", h["name"], "=", h["value"][:300])
        pd = req.get("postData", {}).get("text", "")
        if pd:
            print("  BODY", pd[:800])
        resp = e.get("response", {})
        print("  STATUS", resp.get("status"))
        txt = resp.get("content", {}).get("text", "")
        if txt:
            print("  RESP", txt[:300])
