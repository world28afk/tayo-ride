import io
import json

data = json.load(io.open("proxypin_export_2026-12-04.har".replace("proxipin", "proxypin"), encoding="utf-8"))
entries = data["log"]["entries"]
out = io.open("analysis/out/har_tokens.txt", "w", encoding="utf-8")

for i, e in enumerate(entries):
    txt = e["response"].get("content", {}).get("text", "") or ""
    if "accessToken" in txt or "refreshToken" in txt:
        out.write(f"[{i}] {e['request']['url']}\n{txt[:800]}\n\n")

out.close()
print("done")
