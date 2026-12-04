import io
import json

data = json.load(io.open("proxipin_export_2026-12-04.har".replace("proxipin", "proxypin"), encoding="utf-8"))
entries = data["log"]["entries"]

token = None
did = None
for e in entries:
    for h in e["request"]["headers"]:
        n = h["name"].lower()
        if n == "x-token" and token is None:
            token = h["value"]
        if n in ("did", "x-request-deviceid") and did is None:
            did = h["value"]

print("did:", did)
print("token_len:", len(token) if token else None)
io.open("analysis/out/har_token.txt", "w", encoding="utf-8").write(
    f"did={did}\ntoken={token}\n")
