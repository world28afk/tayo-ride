import re, sys, os

path = sys.argv[1]
out = sys.argv[2]
minlen = int(sys.argv[3]) if len(sys.argv) > 3 else 4

# any byte that can appear in a printable ASCII or UTF-8 sequence
pat = re.compile(rb'[\x20-\x7e\xc2-\xf4][\x20-\x7e\x80-\xbf\xc2-\xf4]{2,}')
n = 0
with open(path, 'rb') as f, open(out, 'w', encoding='utf-8', errors='replace') as w:
    CH = 32 * 1024 * 1024
    prev = b''
    while True:
        chunk = f.read(CH)
        if not chunk:
            break
        buf = prev + chunk
        cut = len(buf) - 4096
        if cut <= 0:
            prev = buf
            continue
        head = buf[:cut]
        prev = buf[cut:]
        for m in pat.finditer(head):
            try:
                s = m.group().decode('utf-8')
            except Exception:
                continue
            if len(s) >= minlen:
                w.write(s + '\n')
                n += 1
    for m in pat.finditer(prev):
        try:
            s = m.group().decode('utf-8')
        except Exception:
            continue
        if len(s) >= minlen:
            w.write(s + '\n')
            n += 1
print('runs', n, 'size', os.path.getsize(out))
