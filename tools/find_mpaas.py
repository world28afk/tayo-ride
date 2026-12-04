import re

s = open('analysis/tayo_u8.txt', encoding='utf-8', errors='replace').read()
lines = s.split('\n')

keys = ['Operation-Type', 'x-mpaas-sign', 'x-mpaas-', 'Ts=', 'Request-Data', 'SignType',
        'mgw', 'mobilegw', 'appkey', 'appKey', 'workspaceId', 'App-Id', 'app-id']
seen = set()
for line in lines:
    for k in keys:
        if k in line and len(line) < 200:
            if line not in seen:
                seen.add(line)
                print(repr(line))
