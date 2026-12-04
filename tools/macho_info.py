import struct, sys, os

p = sys.argv[1]
f = open(p, 'rb')
magic = f.read(4)
print('magic', magic.hex(), 'size', os.path.getsize(p))

def parse_thin(f, base_off, label):
    f.seek(base_off)
    m = f.read(4)
    if m in (b'\xcf\xfa\xed\xfe', b'\xce\xfa\xed\xfe'):
        is64 = m == b'\xcf\xfa\xed\xfe'
        f.seek(base_off)
        hdr = f.read(32 if is64 else 28)
        (magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags) = struct.unpack(
            ('<IiiIIII' if is64 else '<IiiIII'), hdr[:28])
        print(f'[{label}] thin {"64" if is64 else "32"} cputype={hex(cputype & 0xffffffff)} filetype={filetype} ncmds={ncmds} flags={hex(flags)}')
        f.seek(base_off + (32 if is64 else 28))
        off = 0
        for _ in range(ncmds):
            cmd, cmdsize = struct.unpack('<II', f.read(8))
            data = f.read(cmdsize - 8)
            if cmd == 0x19:  # LC_SEGMENT_64
                segname = data[:16].rstrip(b'\0').decode('utf8', 'replace')
                vmaddr, vmsize, fileoff, filesize = struct.unpack('<QQQQ', data[16:48])
                print(f'   SEG {segname:16s} vm={vmaddr:#x} size={vmsize:#x} fileoff={fileoff:#x} filesize={filesize:#x}')
            elif cmd == 0x1:
                segname = data[:16].rstrip(b'\0').decode('utf8', 'replace')
                print(f'   SEG32 {segname}')
            elif cmd == 0x2c:
                name = data[:16].rstrip(b'\0').decode('utf8', 'replace')
                print(f'   LC_ENCRYPTION_INFO_64 cryptid={struct.unpack("<I", data[16:20])[0]}')
            elif cmd == 0xc:
                name = data[:16].rstrip(b'\0').decode('utf8', 'replace')
                print(f'   LC_LOAD_DYLIB {name}')
            elif cmd == 0x80000022:
                print('   LC_DYLD_INFO_ONLY')
            elif cmd == 0x1d:
                print('   LC_CODE_SIGNATURE')
    else:
        print(f'[{label}] not macho: {m.hex()}')

if magic == b'\xca\xfe\xba\xbe':
    n = struct.unpack('>I', f.read(4))[0]
    print('FAT archs', n)
    for i in range(n):
        cpu, sub, off, size, align = struct.unpack('>iiIII', f.read(20))
        print(f'  arch {i}: cpu={hex(cpu & 0xffffffff)} sub={sub} off={off:#x} size={size:#x}')
        parse_thin(f, off, f'arch{i}')
else:
    parse_thin(f, 0, 'main')
