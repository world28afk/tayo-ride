import io
import re

raw = open('analysis/out/h5_login.js', 'rb').read()
s = raw.decode('utf-8', 'replace')
m = re.search(r'brand:"([^"]*)"', s)
print('brand match:', repr(m.group(1)) if m else None)
if m:
    print('codepoints:', [hex(ord(c)) for c in m.group(1)])

m2 = re.search(r'sys:"([^"]*)"', s)
print('sys:', repr(m2.group(1)) if m2 else None)

# also dump surrounding 200 chars as raw utf-8
i = s.find('grant_type:"password"')
print(repr(s[i:i + 260]))
