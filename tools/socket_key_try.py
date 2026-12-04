import base64
import io
import json
import os
import socket
import sys
from datetime import datetime, timedelta, timezone

sys.path.insert(0, 'tools')
import disas

from Crypto.Cipher import AES, PKCS1_v1_5
from Crypto.PublicKey import RSA
from Crypto.Util.Padding import pad

KEY = b'TAYOBTa1YCWc2gTS'
TOKEN = io.open('analysis/out/har4_token.txt', encoding='utf-8').read().splitlines()[0].strip()

# 车辆信息
import urllib.request
req = urllib.request.Request('https://tbox.zontesmotor.com/zontespkeapp/api/pkeapp/gx/pke/carData/getHomeData')
req.add_header('X-Token', TOKEN)
car = json.load(urllib.request.urlopen(req, timeout=20))['data']['myCarData']
USER = car['userCode']
MCUID = car['mcuid']


def aes(data):
    return AES.new(KEY, AES.MODE_ECB).encrypt(pad(data, 16, style='x923'))


def build_frame():
    rnd = os.urandom(4).hex().upper()
    enc1 = aes(bytes.fromhex(MCUID))
    e2 = bytearray(enc1)
    for i in range(4):
        e2[12 + i] ^= bytes.fromhex(rnd)[i]
    dt = datetime.now(timezone(timedelta(hours=8)))
    date_str = dt.strftime('%Y%m%d%H%M%S') + f'{dt.microsecond // 10000:02d}'
    e3 = AES.new(bytes(e2), AES.MODE_ECB).encrypt(pad(date_str.encode(), 16, style='x923')).hex()
    frame = f'*UL,{USER},20F74AB4-C1A3-4F69-8B68-C0C70B595536,113.114227,22.561628,{rnd},{e3},1.67#'
    return frame


def read_response(sock):
    sock.settimeout(8)
    data = b''
    try:
        while b'#' not in data:
            chunk = sock.recv(4096)
            if not chunk:
                break
            data += chunk
    except Exception:
        pass
    return data


# 从二进制里收集所有 294 字节 SPKI 候选
candidates = []
d = disas._f
d.seek(0)
blob = d.read()
idx = 0
while True:
    i = blob.find(b'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ', idx)
    if i < 0:
        break
    j = i
    while j < len(blob) and blob[j:j + 1] in b'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=':
        j += 1
    s = blob[i:j].decode('ascii', 'ignore')
    for cut in range(0, min(20, len(s))):
        cand = s[cut:cut + 392]
        if len(cand) != 392:
            continue
        try:
            der = base64.b64decode(cand)
        except Exception:
            continue
        if len(der) != 294 or der[-5:] != bytes.fromhex('0203010001'):
            continue
        try:
            key = RSA.import_key(der)
        except Exception:
            continue
        if key.size_in_bits() == 2048 and (i, cut) not in candidates:
            candidates.append((i, cut, key))
    idx = i + 1

print('candidates', len(candidates), [(hex(i), c) for i, c, _ in candidates])
frame = build_frame()
print('frame', frame)

for i, cut, key in candidates:
    try:
        cipher = PKCS1_v1_5.new(key).encrypt(frame.encode())
        s = socket.create_connection(('www.sharpon.com', 4510), timeout=15)
        s.sendall(cipher)
        resp = read_response(s)
        s.close()
        print(hex(i), cut, '->', resp[:120])
    except Exception as e:
        print(hex(i), cut, 'ERR', e)
