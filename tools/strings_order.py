import io
import plistlib

p = r'analysis/tayo/Payload/升仕智能.app/en.lproj/Localizable.strings'
d = plistlib.load(open(p, 'rb'))
keys = list(d.keys())
out = io.open('analysis/out/strings_order.txt', 'w', encoding='utf-8')

targets = ['ESS', '爆闪', '坐垫', '断电', 'pke参数']
for i, k in enumerate(keys):
    if any(t in k for t in targets):
        lo = max(0, i - 6)
        hi = min(len(keys), i + 7)
        out.write(f'--- around [{i}] {k}\n')
        for j in range(lo, hi):
            out.write(f'  [{j}] {keys[j]!r} => {d[keys[j]]!r}\n')
        out.write('\n')

out.close()
print('total keys', len(keys))
