import struct, sys

p = r'analysis/tayo/Payload/升仕智能.app/升仕智能'
f = open(p, 'rb')
magic = f.read(4)
assert magic == b'\xcf\xfa\xed\xfe'
hdr = f.read(28)
magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags = struct.unpack('<IiiIIII', hdr)
f.seek(32)
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack('<II', f.read(8))
    data = f.read(cmdsize - 8)
    if cmd == 0x2:  # LC_SYMTAB
        symoff, nsyms, stroff, strsize = struct.unpack('<IIII', data[:16])
        print('LC_SYMTAB symoff', symoff, 'nsyms', nsyms, 'stroff', stroff, 'strsize', strsize)
        f.seek(symoff)
        names = []
        for i in range(min(nsyms, 400000)):
            n_strx, n_type, n_sect, n_desc, n_value = struct.unpack('<IBBHQ', f.read(16))
            names.append((n_strx, n_type, n_sect, n_value))
        print('read', len(names), 'symbols')
        f.seek(stroff)
        strtab = f.read(strsize)
        out = []
        for n_strx, n_type, n_sect, n_value in names:
            end = strtab.find(b'\0', n_strx)
            s = strtab[n_strx:end].decode('utf8', 'replace')
            out.append(f'{n_value:#x}\t{n_type:#x}\t{n_sect}\t{s}')
        open('analysis/out/symbols.txt', 'w', encoding='utf-8').write('\n'.join(out))
        print('wrote symbols', len(out))
    elif cmd == 0x19:
        segname = data[:16].rstrip(b'\0').decode()
        if segname == '__TEXT':
            vmaddr, vmsize, fileoff, filesize = struct.unpack('<QQQQ', data[16:48])
            print('__TEXT vmaddr', hex(vmaddr), 'fileoff', hex(fileoff), 'filesize', hex(filesize))
