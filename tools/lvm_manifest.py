import sys, json, re
sys.path.insert(0, 'tools')
import macho_binds as MB

data = open(MB.BIN, 'rb').read()


def vm2off(a):
    for name, vm, vsize, off, fsize, sects in MB.SEGS:
        if vm <= a < vm + vsize:
            return off + (a - vm)
    return None


for start in (0x10dc36e10, 0x10dc2f780):
    fo = vm2off(start)
    depth = 0
    end = None
    for i in range(fo, fo + 400000):
        c = data[i]
        if c == 0x7b:
            depth += 1
        elif c == 0x7d:
            depth -= 1
            if depth == 0:
                end = i + 1
                break
    s = data[fo:end].decode('utf-8', errors='replace')
    print('===', hex(start), 'len', len(s))
    try:
        j = json.loads(s)
        print('keys', list(j.keys()))
        print('forceInit', j.get('forceInit'), 'items', len(j.get('items', [])))
        for it in j.get('items', [])[:6]:
            print('  ', it)
    except Exception as ex:
        print('json err', ex)
    for m in re.finditer(r'"([A-Za-z0-9+/=]{40,})"', s):
        print('BLOB', len(m.group(1)), m.group(1)[:60])
