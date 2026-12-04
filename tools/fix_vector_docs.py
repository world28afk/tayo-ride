import io

p = 'docs/03-BLE协议规范.md'
s = io.open(p, encoding='utf-8').read()
s = s.replace('AES-128-ECB/PKCS7', 'AES-128-ECB（无 PKCS7 填充）')
s = s.replace('enc1 = AES128-ECB-PKCS7( bytes(M), key = bytes(K0) )',
              'enc1 = AES128-ECB( bytes(M), key = bytes(K0) )   # 无填充，长度须为 16 的倍数')
s = s.replace('enc3 = AES128-ECB-PKCS7( bytes(pkeHex), key = bytes(enc2) )',
              'enc3 = AES128-ECB( bytes(pkeHex), key = bytes(enc2) )')
s = s.replace('''pkeCode    = "PKE1234567890"
mcuid      = "a1b2c3d4e5f60718293a4b5c6d7e8f90"
randomCode = "1a2b3c4d"

signature  = "55e8de4e737072da5c5268d5b30dbf9c"''',
              '''pkeCode    = "PKE1234567890AB"          # 必须 16 字符
mcuid      = "a1b2c3d4e5f60718293a4b5c6d7e8f90"
randomCode = "1a2b3c4d"

signature  = "05ecb06d2ba643ba6231f70c6553ceff"''')
s = s.replace('| 用了 CBC | 原版是 `kCCOptionECBMode`，无 IV |',
              '| 用了 CBC 或 PKCS7 | 原版是 `kCCOptionECBMode`，无 IV、**无填充**；明文长度须为 16 的倍数，否则 CCCrypt 返回 -4303 |')
io.open(p, 'w', encoding='utf-8', newline='\n').write(s)

old_vec = ('pke=PKE1234567890  mcuid=a1b2c3d4e5f60718293a4b5c6d7e8f90  random=1a2b3c4d\n'
           'signature=55e8de4e737072da5c5268d5b30dbf9c')
new_vec = ('pke=PKE1234567890AB  mcuid=a1b2c3d4e5f60718293a4b5c6d7e8f90  random=1a2b3c4d\n'
           'signature=05ecb06d2ba643ba6231f70c6553ceff')

for p2 in ['README.md', 'docs/README.md']:
    t = io.open(p2, encoding='utf-8').read()
    t = t.replace('AES-128-ECB/PKCS7', 'AES-128-ECB（无填充）')
    t = t.replace(old_vec, new_vec)
    t = t.replace('| 签名测试向量 | `55e8de4e737072da5c5268d5b30dbf9c` |',
                  '| 签名测试向量 | `05ecb06d2ba643ba6231f70c6553ceff` |')
    io.open(p2, 'w', encoding='utf-8', newline='\n').write(t)

print('ok')
