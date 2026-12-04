import re, sys, os

path = sys.argv[1]
out = sys.argv[2]
minlen = int(sys.argv[3]) if len(sys.argv) > 3 else 5

# printable ASCII (0x20-0x7e) plus tab
pat = re.compile(rb'[\x20-\x7e\t]{%d,}' % minlen)
n = 0
with open(path, 'rb') as f, open(out, 'w', encoding='utf-8', errors='replace') as w:
    # read in overlapping chunks to avoid splitting runs
    CH = 32 * 1024 * 1024
    prev = b''
    while True:
        chunk = f.read(CH)
        if not chunk:
            break
        buf = prev + chunk
        # keep last 4KB for overlap (runs longer than that are rare)
        cut = len(buf) - 4096
        if cut <= 0:
            prev = buf
            continue
        head = buf[:cut]
        prev = buf[cut:]
        for m in pat.finditer(head):
            s = m.group().decode('utf-8', 'replace')
            w.write(s + '\n')
            n += 1
    for m in pat.finditer(prev):
        w.write(m.group().decode('utf-8', 'replace') + '\n')
        n += 1
print('runs', n, 'size', os.path.getsize(out))
