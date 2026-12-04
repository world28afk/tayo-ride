import io
import json

path = "proxypin_export_2026-12-04(1).har"
data = json.load(io.open(path, encoding="utf-8"))
entries = data["log"]["entries"]
out = io.open("analysis/out/har2_detail.txt", "w", encoding="utf-8")

for i, e in enumerate(entries):
    u = e["request"]["url"]
    if "zontes" not in u:
        continue
    if "/assets/" in u:
        continue
    out.write("=" * 100 + "\n")
    out.write(f"[{i}] {e['request']['method']} {u}\n")
    pd = e["request"].get("postData", {}).get("text", "")
    if pd:
        out.write(f"  BODY {pd[:400]}\n")
    resp = e["response"]
    out.write(f"  STATUS {resp.get('status')}\n")
    txt = resp.get("content", {}).get("text", "")
    if txt:
        out.write(f"  RESP {txt[:1200]}\n")

out.close()
print("done")
