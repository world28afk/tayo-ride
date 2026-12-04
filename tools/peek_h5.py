import io
import re

s = io.open('analysis/out/h5_index.html', encoding='utf-8', errors='replace').read()
print(s[:1200])
print('--- scripts ---')
for m in re.findall(r'<script[^>]*src="([^"]+)"', s)[:20]:
    print(m)
print('--- links ---')
for m in re.findall(r'href="([^"]+)"', s)[:20]:
    print(m)
