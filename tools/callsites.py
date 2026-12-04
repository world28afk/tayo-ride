import sys
sys.path.insert(0, 'tools')
import disas
import re

sites = [0x10098765c, 0x100987b70, 0x1009881f0, 0x100988928, 0x100b3e344, 0x100b3e9f0,
         0x100c06dc0, 0x100c0719c, 0x100c07578, 0x100c079a8]
for s in sites:
    start = s - 0x140
    print('=' * 20, hex(s))
    for line in disas.disas(start, 90):
        if '; ' in line or 'msg:' in line or 'ret' in line:
            print(line)
