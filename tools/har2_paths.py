import io
import json
from urllib.parse import urlparse

path = "proxypin_export_2026-12-04(1).har"
data = json.load(io.open(path, encoding="utf-8"))
entries = data["log"]["entries"]
print("entries", len(entries))

out = io.open("analysis/out/har2_paths.txt", "w", encoding="utf-8")
seen = {}
for i, e in enumerate(entries):
    u = urlparse(e["request"]["url"])
    if "zontes" not in u.netloc and "zontesmotor" not in u.netloc:
        continue
    if "/assets/" in u.path:
        continue
    key = (e["request"]["method"], u.netloc, u.path)
    seen.setdefault(key, []).append(i)

for (method, host, p), idxs in sorted(seen.items()):
    out.write(f"{method}\t{host}{p}\t{len(idxs)}\n")
out.close()
print("unique", len(seen))
