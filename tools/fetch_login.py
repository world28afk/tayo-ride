import io
import re
import urllib.request

u = 'https://m.zontes.com/BoxApp/UserCenter/Login.html'
r = urllib.request.Request(u, headers={'User-Agent': 'Mozilla/5.0'})
b = urllib.request.urlopen(r, timeout=30).read().decode('utf-8', 'replace')
io.open('analysis/out/login_html.txt', 'w', encoding='utf-8').write(b)
for m in re.finditer(r'<script[^>]*src="([^"]+)"', b):
    print('SRC', m.group(1))
print('len', len(b))
