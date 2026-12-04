import io
import plistlib

base = r'analysis/tayo/Payload/升仕智能.app'
out = io.open('analysis/out/strings_en.txt', 'w', encoding='utf-8')

for name in ['en.lproj/Localizable.strings', 'en.lproj/DYLanguage.strings',
             'zh-Hans.lproj/Localizable.strings']:
    p = base + '\\' + name.replace('/', '\\')
    try:
        d = plistlib.load(open(p, 'rb'))
    except Exception as e:
        out.write(f'== {name} parse error {e}\n')
        continue
    out.write(f'== {name} ({len(d)} keys)\n')
    for k in sorted(d):
        out.write(f'{k} = {d[k]!r}\n')
    out.write('\n')

out.close()
print('done')
