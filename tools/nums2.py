import re
s = open('analysis/tayo_strings.txt', encoding='utf-8', errors='replace').read()
lines = s.split('\n')
nums = sorted(set(l.strip() for l in lines if re.fullmatch(r'\d{3}', l.strip())))
print('3-digit:', nums)
print('4-digit:', sorted(set(l.strip() for l in lines if re.fullmatch(r'\d{4}', l.strip())))[:200])
print('2-digit:', sorted(set(l.strip() for l in lines if re.fullmatch(r'\d{2}', l.strip()))))
