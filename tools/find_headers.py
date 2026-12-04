import re

s = open('analysis/tayo_u8.txt', encoding='utf-8', errors='replace').read()
lines = s.split('\n')
keys = ['X-App', 'X-Client', 'X-Version', 'appVersion', 'AppVersion', 'X-Request',
        'User-Agent', 'X-Device', 'deviceMac', 'X-Token', 'X-Access', 'version']
seen = set()
for line in lines:
    for k in keys:
        if k in line and len(line) < 120:
            if line not in seen:
                seen.add(line)
                print(repr(line))
