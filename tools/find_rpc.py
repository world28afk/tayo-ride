import re

s = open('analysis/tayo_u8.txt', encoding='utf-8', errors='replace').read()
keys = ['mgw', 'rpc', 'RPC', 'gateway', 'mobilegw']
seen = set()
for line in s.split('\n'):
    low = line.lower()
    if any(k in low for k in keys) and len(line) < 160:
        if line not in seen:
            seen.add(line)
for x in sorted(seen)[:80]:
    print(repr(x))
