import io
import json

path = "refer/proxypin_export_2026-12-04(2).har"
data = json.load(io.open(path, encoding="utf-8"))
entries = data["log"]["entries"]
out = io.open("analysis/out/har3_fw.txt", "w", encoding="utf-8")

for i, e in enumerate(entries):
    u = e["request"]["url"]
    if "getFirmWare" in u or "getNotice" in u or "getAlertMessage" in u:
        out.write("=" * 90 + "\n")
        out.write(f"[{i}] {e['request']['method']} {u}\n")
        txt = e["response"].get("content", {}).get("text", "")
        out.write(f"STATUS {e['response'].get('status')}\n{txt[:2500]}\n")
out.close()
print("done")
