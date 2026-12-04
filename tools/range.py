import sys
sys.path.insert(0, 'tools')
import disas
start = int(sys.argv[1], 16)
size = int(sys.argv[2], 16) if len(sys.argv) > 2 else 0x200
print('\n'.join(disas.disas(start, 400, size=size)))
