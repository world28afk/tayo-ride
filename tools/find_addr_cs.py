import sys
from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM

sys.path.insert(0, 'tools')
import disas

target = int(sys.argv[1], 16)
data = open(disas.BIN, 'rb').read()
TEXT_VM = 0x100000000
TEXT_SIZE = 0xc96c000

md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
hits = []
regs = {}
for ins in md.disasm(data[:TEXT_SIZE], TEXT_VM):
    op = ins.mnemonic
    if op == 'adrp':
        parts = ins.op_str.split(', ')
        if len(parts) == 2:
            regs[parts[0]] = int(parts[1].lstrip('#'), 16)
    elif op == 'add':
        parts = ins.op_str.split(', ')
        if len(parts) == 3 and parts[1] in regs and parts[2].startswith('#'):
            tgt = regs[parts[1]] + int(parts[2].lstrip('#'), 16)
            if tgt == target:
                hits.append(ins.address)

print('refs', len(hits), [hex(h) for h in hits[:10]])
for h in hits[:6]:
    print('  ', hex(h), disas.sym_at(h, tol=0x8000))
