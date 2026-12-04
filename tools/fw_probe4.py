import io
import time
import urllib.error
import urllib.parse
import urllib.request

token = io.open("analysis/out/har2_token.txt", encoding="utf-8").read().strip()
BASE = "https://tbox.zontesmotor.com/zontespkeapp/api"
PKE = "868508088585065"
ITEM = "7602877-000101"
out = io.open("analysis/out/fw_probe4.txt", "w", encoding="utf-8")


def get(path):
    for _ in range(2):
        req = urllib.request.Request(BASE + path, method="GET")
        req.add_header("X-Token", token)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except Exception:
            time.sleep(3)
    return "ERR", ""


for fw in [1, 2, 3, 4, 5, 6, 7, 8]:
    s, b = get(f"/pkeapp/gx/pke/version/getInstrumentList?firmware={fw}&itemCode={ITEM}")
    out.write(f"firmware={fw} -> {s} {b[:220]}\n")
    time.sleep(1.5)

for q in [
    f"/pkeapp/gx/pke/version/getFirmWareList/redis?pkeCode={PKE}&itemCode={ITEM}",
    f"/pkeapp/gx/pke/version/getFirmWareList/redis?pkeCode={PKE}&versionCode=1",
    f"/pkeapp/gx/pke/version/getFirmWareList/redis?pkeCode={PKE}&iType=1",
]:
    s, b = get(q)
    out.write(f"{q} -> {s} {b[:220]}\n")
    time.sleep(1.5)

out.close()
print("done")
