import io
import json

path = "proxypin_export_2026-12-04.har"
data = json.load(io.open(path, encoding="utf-8"))
entries = data["log"]["entries"]
out = io.open("analysis/out/har_dump.txt", "w", encoding="utf-8")

for i, e in enumerate(entries):
    req = e["request"]
    url = req["url"]
    out.write("=" * 100 + "\n")
    out.write(f"[{i}] {req['method']} {url}\n")
    for h in req["headers"]:
        out.write(f"  H {h['name']}: {h['value']}\n")
    pd = req.get("postData", {})
    if pd:
        out.write(f"  BODY({pd.get('mimeType','')}): {pd.get('text','')[:2000]}\n")
    resp = e.get("response", {})
    out.write(f"  STATUS {resp.get('status')}\n")
    txt = resp.get("content", {}).get("text", "")
    if txt:
        out.write(f"  RESP: {txt[:1500]}\n")

out.close()
print("entries", len(entries))
