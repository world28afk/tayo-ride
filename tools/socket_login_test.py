import base64
import io
import json
import socket
import struct
import time
from datetime import datetime, timedelta, timezone

from Crypto.Cipher import AES
from Crypto.PublicKey import RSA
from Crypto.Cipher import PKCS1_v1_5
from Crypto.Util.Padding import pad

KEY = b'TAYOBTa1YCWc2gTS'
PUB = base64.b64decode(
    'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAo2zM2o92+nnaCrBpst+uscIpU9n6eiBIFu6131I+rCu6edcBptmKUCtXL8yKtVDKRgbawO4F7E03YFy6+IbKxpZrtZueptSSxwxqFUD5065BDjxqu7m+jbUvgljsCjeqE6jg17vmdNy2HOi8mfLzH+ERnlHJCgw/hnfys9jYeae75BpwQzFFBqr/VXQ4VNjokjpPLDxQOWWaXsJ2nY/v2U6FsD1d1zikyzajon+E68gisjP4nNhSjE2c99J3bpN43EVK/9anvLat1yGfhipCalqf6EuF0j0fM73vHC29KzotFIGYQlGYfO60mEYJUPFOA+vXUiOdBirD20s6kj+f/hnfys9j'
)


def aes(data):
    cipher = AES.new(KEY, AES.MODE_ECB)
    return cipher.encrypt(pad(data, 16, style='x923'))


def hexs(b):
    return b.hex()


def enc3(mcuid, rnd, dt):
    enc1 = aes(bytes.fromhex(mcuid))
    e2 = bytearray(enc1)
    r = bytes.fromhex(rnd)
    for i in range(4):
        e2[12 + i] ^= r[i]
    date_str = dt.strftime('%Y%m%d%H%M%S') + f'{dt.microsecond // 10000:02d}'
    plain = date_str.encode()
    return hexs(aes(plain).lstrip(b'\x00')) if False else hexs(AES.new(bytes(e2), AES.MODE_ECB).encrypt(pad(plain, 16, style='x923')))


def rsa_encrypt(text):
    key = RSA.import_key(PUB)
    return PKCS1_v1_5.new(key).encrypt(text.encode())


token = io.open('analysis/out/har4_token.txt', encoding='utf-8').read().splitlines()[0].strip()
import urllib.request
req = urllib.request.Request('https://tbox.zontesmotor.com/zontespkeapp/api/pkeapp/gx/pke/carData/getHomeData')
req.add_header('X-Token', token)
data = json.load(urllib.request.urlopen(req, timeout=20))['data']
car = data['myCarData']
user = car['userCode']
mcuid = car['mcuid']
print('user', user, 'mcuid', mcuid)

rnd = '%08X' % (int.from_bytes(bytes([__import__('os').urandom(1)[0] for _ in range(4)]), 'big'))
dt = datetime.now(timezone(timedelta(hours=8)))
e3 = enc3(mcuid, rnd, dt)
frame = f'*UL,{user},20F74AB4-C1A3-4F69-8B68-C0C70B595536,113.114227,22.561628,{rnd},{e3},1.67#'
print('frame', frame)
cipher = rsa_encrypt(frame)
print('rsa len', len(cipher))

s = socket.create_connection(('www.sharpon.com', 4510), timeout=20)
s.sendall(cipher)
s.settimeout(15)
try:
    resp = s.recv(4096)
    print('resp', resp)
except Exception as e:
    print('recv err', e)
s.close()
