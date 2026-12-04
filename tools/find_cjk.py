import io
import sys
sys.path.insert(0, 'tools')
import disas

d = disas._f
d.seek(0)
blob = d.read()

needles = ['ESS', '坐垫', '油箱', '断电', '语言', '氛围', '胎压', '寻车', '投影', '投屏', '双闪', '自动']
out = io.open('analysis/out/cjk_hits2.txt', 'w', encoding='utf-8')
for n in needles:
    b = n.encode('utf-16-le')
    idx = 0
    hits = []
    while True:
        i = blob.find(b, idx)
        if i < 0:
            break
        win = blob[max(0, i - 40):i + 60]
        # align to 2
        if len(win) % 2:
            win = win[:-1]
        try:
            s = win.decode('utf-16-le', 'replace')
        except Exception:
            s = ''
        hits.append((i, s))
        idx = i + 2
    out.write(f'### {n} U16 {len(hits)}\n')
    for off, s in hits[:25]:
        out.write(f'   {hex(off)}  {s!r}\n')
out.close()
print('done')
