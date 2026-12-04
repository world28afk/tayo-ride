import io
import json

data = json.load(io.open("proxypin_export_2026-12-04.har".replace("proxipin", "proxypin"), encoding="utf-8"))
entries = data["log"]["entries"]

for i, e in enumerate(entries):
    url = e["request"]["url"]
    if "getMyMotorList" in url:
        print("INDEX", i, url)
        for h in e["request"]["headers"]:
            v = h["value"]
            if h["name"].lower() in ("x-token", "authorization") and len(v) > 40:
                v = v[:20] + "..." + v[-6:]
            print("  H", h["name"], "=", ascii(v)[:200])
        pd = e["request"].get("postData", {}).get("text", "")
        print("  BODY:", ascii(pd)[:400])
        print("  STATUS:", e["response"].get("status"))
        print("  RESP:", ascii(e["response"].get("content", {}).get("text", ""))[:400])
        print()
