import struct

d = open(r'analysis/tayo/Payload/升仕智能.app/升仕智能', 'rb').read()

cands = {
    '双闪': '双闪',
    '坐垫': '坐垫',
    '紧急刹车': '紧急刹车',
    '车辆设置': '车辆设置',
}
for name, text in cands.items():
    u16 = text.encode('utf-16-le')
    idx = d.find(u16)
    print(name, 'utf16le at', hex(idx) if idx >= 0 else 'none')
    if idx >= 0:
        print('   ctx', d[max(0, idx - 40): idx + 60].hex(' '))
