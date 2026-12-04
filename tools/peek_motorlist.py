import io
import re

s = io.open('analysis/out/h5_motorlist.js', encoding='utf-8', errors='replace').read()
print('size', len(s))
for m in re.findall(r'url:\s*[`"\']([^`"\']+)[`"\']', s):
    print('url:', m)
for m in re.findall(r'["\'](/(?:pkeapp|ma|tayo)[A-Za-z0-9_/\-]+)["\']', s):
    print('path:', m)
i = s.find('getMy')
print(repr(s[max(0, i - 300): i + 400]) if i >= 0 else 'no getMy')
