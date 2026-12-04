import io
import re

s = io.open('analysis/out/strings_en.txt', encoding='utf-8').read()
out = io.open('analysis/out/strings_settings.txt', 'w', encoding='utf-8')

keywords = ['ess', 'cushion', 'seat', 'flash', 'double', 'tank', 'brake', 'param',
            'setting', 'switch', 'auto', 'light', 'lock', 'key', 'power', 'voltage',
            'sensitivity', 'distance', 'welcome', 'follow']

for line in s.split('\n'):
    if ' = ' not in line:
        continue
    key, _, value = line.partition(' = ')
    low = (key + ' ' + value).lower()
    if any(k in low for k in keywords):
        out.write(line + '\n')

out.close()
print('done')
