import io

s = io.open('analysis/out/strings_en.txt', encoding='utf-8').read()
out = io.open('analysis/out/strings_keys.txt', 'w', encoding='utf-8')

for line in s.split('\n'):
    if ' = ' not in line:
        continue
    key, _, value = line.partition(' = ')
    low = value.lower()
    if any(k in low for k in ['ess ', 'double', 'cushion', 'seat', 'flash', 'tank',
                              'parameter', 'sensitivity', 'welcome', 'goodbye',
                              'auto lock', 'auto-lock', 'power on', 'power off']):
        out.write(f'{key}  ==>  {value}\n')

out.close()
print('done')
