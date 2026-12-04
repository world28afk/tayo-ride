import sys
sys.path.insert(0, 'tools')
import disas

for a in [int(x, 16) for x in sys.argv[1:]]:
    print(hex(a), '->', disas.resolve(a))
