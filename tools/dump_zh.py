import io
import json
import os
import plistlib

payload = os.path.join('analysis', 'tayo', 'Payload')
app = None
for name in os.listdir(payload):
    if name.endswith('.app'):
        app = os.path.join(payload, name)
        break
print('app', repr(app))
out = io.open('analysis/out/zh_keys.json', 'w', encoding='utf-8')
res = {}
for name in ['zh-Hans.lproj/Localizable.strings', 'zh-Hans.lproj/DYLanguage.strings']:
    p = os.path.join(app, *name.split('/'))
    try:
        d = plistlib.load(open(p, 'rb'))
    except Exception as e:
        res[name] = {'error': str(e)}
        continue
    res[name] = dict(d)
out.write(json.dumps(res, ensure_ascii=False, indent=1))
out.close()
print('done', {k: len(v) for k, v in res.items()})
