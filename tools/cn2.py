import io, re
s = open('analysis/tayo_u8.txt', encoding='utf-8', errors='replace').read()
lines = s.split('\n')
keys = ['投屏', '导航', '仪表', '固件', '油耗', '小计里程', '刷写', '升级', '里程']
out = io.open('analysis/out/cn.txt', 'w', encoding='utf-8')
for k in keys:
    out.write('#' * 10 + ' ' + k + '\n')
    seen = set()
    n = 0
    for l in lines:
        if k in l and len(l) < 100:
            if l in seen:
                continue
            seen.add(l)
            out.write(l + '\n')
            n += 1
            if n > 60:
                break
out.close()
print('ok')
