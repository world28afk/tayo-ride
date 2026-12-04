"""mitmproxy 抓包插件：只打印登录相关请求，便于核对官方 App 的真实请求头。

用法（Windows）：
  1. pip install mitmproxy
  2. mitmdump -s tools/mitm_capture.py -p 8080
  3. iPhone 与电脑同一 WiFi，HTTP 代理指向 电脑IP:8080
  4. 浏览器访问 http://mitm.it 安装证书，并在「设置 → 通用 → 关于 → 证书信任设置」里信任
  5. 打开官方 App 登录一次，终端会打印完整请求

输出会写到 mitm-login.txt。
"""
import io
import json
from mitmproxy import http

LOG = "mitm-login.txt"


def _dump(title: str, flow: http.HTTPFlow) -> None:
    req = flow.request
    with io.open(LOG, "a", encoding="utf-8") as f:
        f.write(f"\n===== {title} =====\n")
        f.write(f"{req.method} {req.pretty_url}\n")
        for k, v in req.headers.items():
            f.write(f"{k}: {v}\n")
        body = req.get_text(strict=False) or ""
        if body:
            f.write(f"\n{body[:4000]}\n")
        if flow.response:
            f.write(f"--- response {flow.response.status_code} ---\n")
            f.write((flow.response.get_text(strict=False) or "")[:2000] + "\n")


def request(flow: http.HTTPFlow) -> None:
    url = flow.request.pretty_url
    if "/oauth2/token" in url or "mgw.htm" in url or "/login" in url:
        _dump("LOGIN", flow)


def response(flow: http.HTTPFlow) -> None:
    url = flow.request.pretty_url
    if "/oauth2/token" in url and flow.response:
        try:
            data = json.loads(flow.response.get_text(strict=False) or "{}")
            with io.open(LOG, "a", encoding="utf-8") as f:
                f.write(f"\n--- token keys: {list((data.get('data') or {}).keys())}\n")
        except Exception:
            pass
