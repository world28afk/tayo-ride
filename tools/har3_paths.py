import io
import json
from urllib.parse import urlparse

path = "refer/proxypin_export_2026-12-04(2).har"
data = json.load(io.open(path, encoding="utf-8"))
entries = data["log"]["entries"]
print("entries", len(entries))

out = io.open("analysis/out/har3_paths.txt", "w", encoding="utf-8")
seen = {}
for e in entries:
    u = urlparse(e["request"]["url"])
    if "/assets/" in u.path:
        continue
    key = (e["request"]["method"], u.netloc, u.path)
    seen.setdefault(key, []).append(e["response"].get("status"))

for (method, host, p), st in sorted(seen.items()):
    out.write(f"{method}\t{host}{p}\t{st[:3]}\n")
out.close()
print("unique", len(seen))
