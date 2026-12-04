import io
import json

d = json.load(io.open('refer/proxypin_export_2026-12-04(3).har', encoding='utf-8'))
e = d['log']['entries'][227]
req = e['request']['postData']['text']
resp = e['response']['content']['text']


def to_bytes(s):
    try:
        return s.encode('latin-1')
    except Exception:
        return s.encode('utf-8')


rb = to_bytes(req)
sb = to_bytes(resp)
io.open('analysis/out/mgw_request.bin', 'wb').write(rb)
io.open('analysis/out/mgw_response.bin', 'wb').write(sb)
print('req', len(rb), rb[:32].hex())
print('resp', len(sb), sb[:32].hex())
