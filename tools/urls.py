import re
s = open('analysis/tayo_strings.txt', encoding='utf-8', errors='replace').read()
lines = s.split('\n')
seen = set()
for l in lines:
    if 'ashx' in l or ('/api/' in l) or l.startswith('/BoxApp') or 'zontespkeapp' in l:
        for m in re.findall(r'(?:https?://[^\s"\']+|/[A-Za-z0-9_\-/\.]+\.(?:ashx|html|aspx|do|json|php))', l):
            if m not in seen:
                seen.add(m)
for x in sorted(seen):
    print(x)
