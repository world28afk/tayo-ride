import io
import json
import os
import socket
import time
import urllib.request
from datetime import datetime, timedelta, timezone

from Crypto.Cipher import AES
from Crypto.Util.Padding import pad

KEY = b'TAYOBTa1YCWc2gTS'
TOKEN = io.open('analysis/out/har4_token.txt', encoding='utf-8').read().splitlines()[0].strip()
req = urllib.request.Request('https://tbox.zontesmotor.com/zontespkeapp/api/pkeapp/gx/pke/carData/getHomeData')
req.add_header('X-Token', TOKEN)
car = json.load(urllib.request.urlopen(req, timeout=20))['data']['myCarData']
USER = car['userCode']
MCUID = car['mcuid']
PKE = car['carCode']


def aes(data):
    return AES.new(KEY, AES.MODE_ECB).encrypt(pad(data, 16, style='x923'))


def enc3(rnd):
    enc1 = aes(bytes.fromhex(MCUID))
    e2 = bytearray(enc1)
    for i in range(4):
        e2[12 + i] ^= bytes.fromhex(rnd)[i]
    dt = datetime.now(timezone(timedelta(hours=8)))
    date_str = dt.strftime('%Y%m%d%H%M%S') + f'{dt.microsecond // 10000:02d}'
    return AES.new(bytes(e2), AES.MODE_ECB).encrypt(pad(date_str.encode(), 16, style='x923')).hex()


def read(s, timeout=10):
    s.settimeout(timeout)
    data = b''
    try:
        while b'#' not in data:
            chunk = s.recv(4096)
            if not chunk:
                break
            data += chunk
    except Exception:
        pass
    return data


s = socket.create_connection(('www.sharpon.com', 4510), timeout=15)
rnd = os.urandom(4).hex().upper()
s.sendall(f'*UL,{USER},20F74AB4-C1A3-4F69-8B68-C0C70B595536,113.114227,22.561628,{rnd},{enc3(rnd)},1.67#'.encode())
print('login', read(s))
time.sleep(1)
for mark in ['*RE,', '*ULoc,', '*UClear,']:
    rnd = os.urandom(4).hex().upper()
    s.sendall(f'{mark}{USER},{PKE},{rnd},{enc3(rnd)}'.encode())
    print(mark, read(s))
    time.sleep(1)
s.close()
