import struct

path = r'analysis/tayo/Payload/升仕智能.app/升仕智能'
data = open(path, 'rb').read()
print('size', len(data))

hits = {}
n = len(data) - 8
for i in range(0, n):
    a, b = struct.unpack_from('<HH', data, i)
    if 0x4E00 <= a <= 0x9FFF and 0x4E00 <= b <= 0x9FFF:
        tail = data[i + 4:i + 8]
        if tail == b'\x00\x00\x00\x00':
            word = chr(a) + chr(b)
            hits[word] = hits.get(word, 0) + 1

print('candidates', len(hits))
for w, c in sorted(hits.items(), key=lambda kv: -kv[1])[:200]:
    print(w, c)
