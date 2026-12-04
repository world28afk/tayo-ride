import struct, sys, os

p = r'analysis/tayo/Payload/升仕智能.app/升仕智能'
f = open(p, 'rb')
hdr = f.read(32)
magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags = struct.unpack('<IiiIIII', hdr[:28])
print('ncmds', ncmds, 'sizeofcmds', sizeofcmds)
cmds = []
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack('<II', f.read(8))
    data = f.read(cmdsize - 8)
    cmds.append((cmd, data))

sym = [c for c in cmds if c[0] == 0x2][0][1]
symoff, nsyms, stroff, strsize = struct.unpack('<IIII', sym[:16])
print('nsyms', nsyms, 'strsize', strsize)

f.seek(symoff)
raw = f.read(nsyms * 16)
f.seek(stroff)
strtab = f.read(strsize)

os.makedirs('analysis/out', exist_ok=True)
out = open('analysis/out/symbols.tsv', 'w', encoding='utf-8')
n = 0
for i in range(nsyms):
    n_strx, n_type, n_sect, n_desc, n_value = struct.unpack_from('<IBBHQ', raw, i * 16)
    end = strtab.find(b'\0', n_strx)
    if end < 0:
        continue
    s = strtab[n_strx:end].decode('utf8', 'replace')
    out.write(f'{n_value:x}\t{n_type:x}\t{n_sect}\t{s}\n')
    n += 1
out.close()
print('wrote', n)
