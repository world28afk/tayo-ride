# 已知答案向量（合成 mcuid，不含真实车辆标识）
from Crypto.Cipher import AES

KEY = b'TAYOBTa1YCWc2gTS'
mcuid = '00112233445566778899AABBCCDDEEFF'
random = 'A1B2C3D4'
ts = '1970010108000000'

e1 = AES.new(KEY, AES.MODE_ECB).encrypt(bytes.fromhex(mcuid))
e2 = bytearray(e1)
for i in range(4):
    e2[12 + i] ^= bytes.fromhex(random)[i]
e3 = AES.new(bytes(e2), AES.MODE_ECB).encrypt(ts.encode())
print('enc1', e1.hex())
print('enc2', bytes(e2).hex())
print('enc3', e3.hex())
print('login', f'*UL,Z1,DEVICE,113.114227,22.561628,{random},{e3.hex()},1.67#')
print('cmd  ', f'*ULoc,Z1,PKE1,{random},{e3.hex()}#')
