import re
s = open('analysis/tayo_strings.txt', encoding='utf-8', errors='replace').read()
lines = s.split('\n')
nums = sorted(set(l for l in lines if re.fullmatch(r'0\d\d', l)))
print('3-digit 0xx:', nums)
# protocol-ish tokens
for pat in [r'^\*AT', r'^\*BT', r'^\*UL', r'^0\d\d\d$', r'^[A-Z]{2},']:
    hits = sorted(set(l for l in lines if re.match(pat, l) and len(l) < 120))
    print(pat, len(hits))
    for h in hits[:40]:
        print('   ', repr(h))
