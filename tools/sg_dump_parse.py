"""Parse Documents/sg_dump.bin produced by SignCapture.dylib.

File layout (written by the dylib):
    BLOCK addr=0x... len=0x...
    <len raw bytes>
    BLOCK addr=0x... len=0x...
    ...

Usage:
    python tools/sg_dump_parse.py sg_dump.bin [--table 0x10e7a6a48]

Prints:
  * the LVM module-table global, its pointer and the first 0x400 bytes
  * every place the (8801,4,1) / (8801,19,3) / (8801,19,4) triple occurs,
    together with the 64 bytes that follow
  * the __DATA / __DATA_CONST coverage so the dump can be matched against
    the static binary
"""

import re
import struct
import sys

BLOCK = re.compile(rb'BLOCK addr=0x([0-9a-f]+) len=0x([0-9a-f]+)\n')
TABLE_VM = 0x10e7A6A48


def load(path):
    data = open(path, 'rb').read()
    blocks = []
    pos = 0
    while True:
        m = BLOCK.match(data, pos)
        if not m:
            break
        addr = int(m.group(1), 16)
        ln = int(m.group(2), 16)
        start = m.end()
        blocks.append((addr, data[start:start + ln]))
        pos = start + ln
    return blocks


class Space:
    def __init__(self, blocks):
        self.blocks = blocks

    def read(self, addr, n):
        for a, b in self.blocks:
            if a <= addr and addr + n <= a + len(b):
                return b[addr - a:addr - a + n]
        return None

    def u64(self, addr):
        d = self.read(addr, 8)
        return struct.unpack('<Q', d)[0] if d else None


def main():
    path = sys.argv[1]
    blocks = load(path)
    print('blocks: %d, total %d bytes' % (len(blocks), sum(len(b) for _, b in blocks)))
    for a, b in blocks:
        print('  %#x .. %#x  (%d)' % (a, a + len(b), len(b)))

    sp = Space(blocks)
    # derive the image base from any __DATA_CONST block (vmaddr - 0xc96c000)
    base = None
    for a, b in blocks:
        if a % 0x1000 == 0 and len(b) > 0x100000:
            cand = a - 0xC96C000
            if sp.read(cand, 4) == b'\xcf\xfa\xed\xfe':
                base = cand
                break
    if base is None:
        for a, b in blocks:
            if len(b) > 0x100000:
                for delta in (0xC96C000, 0xCF0C000):
                    cand = a - delta
                    if sp.read(cand, 4) == b'\xcf\xfa\xed\xfe':
                        base = cand
                        break
            if base:
                break
    print('\nimage base guess: %s' % (hex(base) if base else 'unknown'))

    if base is not None:
        g = base + (TABLE_VM - 0x100000000)
        vec = sp.u64(g)
        print('table global %#x -> %s' % (g, hex(vec) if vec else None))
        raw = sp.read(g, 0x40)
        if raw:
            print('  global bytes:', raw.hex())
        if vec:
            raw = sp.read(vec, 0x200)
            if raw:
                words = struct.unpack('<%dQ' % (len(raw) // 8), raw)
                print('  vector[0..%d]:' % (len(words) - 1))
                for i, w in enumerate(words):
                    if w:
                        print('    [%02d] %#x' % (i, w))

    # scan every block for the (8801, 4, 1) style triples
    print('\nmodule id triples (u16,u16,u16):')
    pats = [(8801, 4, 1), (8801, 19, 3), (8801, 19, 4)]
    for a, b in blocks:
        for i in range(0, len(b) - 16, 2):
            t = struct.unpack('<HHH', b[i:i + 6])
            if t in pats:
                after = b[i:i + 64]
                print('  %#x  %s  %s' % (a + i, t, after.hex()))


if __name__ == '__main__':
    main()
