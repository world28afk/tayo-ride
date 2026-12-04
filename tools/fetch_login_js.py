import io
import urllib.request

base = 'https://m.zontes.com/BoxApp/'
for path in ['js/UserCenter/Login.js', 'js/common.js']:
    url = base + path
    req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0'})
    text = urllib.request.urlopen(req, timeout=30).read().decode('utf-8', 'replace')
    name = 'analysis/out/' + path.replace('/', '_')
    io.open(name, 'w', encoding='utf-8').write(text)
    print(name, len(text))
