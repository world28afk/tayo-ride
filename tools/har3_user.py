import io
import json

path = "refer/proxypin_export_2026-12-04(2).har"
data = json.load(io.open(path, encoding="utf-8"))
out = io.open("analysis/out/har3_user.txt", "w", encoding="utf-8")
for i, e in enumerate(data["log"]["entries"]):
    u = e["request"]["url"]
    if "getUserCenterData" in u or "getDataService" in u:
        out.write(f"[{i}] {u}\n")
        out.write(e["response"].get("content", {}).get("text", "")[:3000] + "\n\n")
out.close()
print("done")
