import io
import json
from urllib.parse import urlparse

data = json.load(io.open("proxypin_export_2026-12-04.har".replace("proxipin", "proxypin"), encoding="utf-8"))
entries = data["log"]["entries"]

seen = {}
for e in entries:
    u = urlparse(e["request"]["url"])
    if "zontes" not in u.netloc:
        continue
    key = (u.netloc, u.path)
    if key not in seen:
        seen[key] = e["response"].get("status")

out = io.open("analysis/out/har_paths.txt", "w", encoding="utf-8")
for (host, path), status in sorted(seen.items()):
    out.write(f"{status}\t{host}{path}\n")
out.close()
print(len(seen))
