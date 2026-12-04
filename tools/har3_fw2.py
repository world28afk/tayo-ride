import io
import json


def fix(s):
    try:
        return s.encode("latin-1").decode("utf-8")
    except Exception:
        return s


path = "refer/proxypin_export_2026-12-04(2).har"
data = json.load(io.open(path, encoding="utf-8"))
entries = data["log"]["entries"]
out = io.open("analysis/out/har3_fw2.txt", "w", encoding="utf-8")

for i, e in enumerate(entries):
    u = e["request"]["url"]
    if "getFirmWare" in u or "getNotice" in u or "getAlertMessage" in u or "getMenu" in u:
        out.write("=" * 90 + "\n")
        out.write(f"[{i}] {e['request']['method']} {u}\n")
        txt = e["response"].get("content", {}).get("text", "")
        txt = fix(txt)
        out.write(f"STATUS {e['response'].get('status')}\n")
        try:
            obj = json.loads(txt)
            out.write(json.dumps(obj, ensure_ascii=False, indent=1)[:12000] + "\n")
        except Exception:
            out.write(txt[:4000] + "\n")
out.close()
print("done")
