import io
import json
from urllib.parse import urlparse

data = json.load(io.open("proxypin_export_2026-12-04.har".replace("proxipin", "proxypin"), encoding="utf-8"))
entries = data["log"]["entries"]
seen = {}
for e in entries:
    u = urlparse(e["request"]["url"])
    if "zontesmotor" not in u.netloc:
        continue
    seen.setdefault(u.path, set()).add(e["request"]["method"])

for path, methods in sorted(seen.items()):
    print(",".join(sorted(methods)), path)
