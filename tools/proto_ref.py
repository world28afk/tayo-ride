#!/usr/bin/env python3
"""升仕智能 BLE 协议参考实现 (用于验证 Swift 端实现)

协议来源: com.tayo.msbox 1.67 逆向
  - BLE: Nordic UART Service 6e400001/2/3
  - 帧: *BT,<pke>,10,<channel>,<mark>[,<payload>]#
  - 响应: *AT,<pke>,10,<channel>,<a>[,<b>]#
  - 加密: AES-128-ECB/PKCS7, 静态密钥 "TAYOBTa1YCWc2gTS"
"""
from __future__ import annotations

import binascii
import hashlib
from dataclasses import dataclass

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

TRANSPORT_KEY = b"TAYOBTa1YCWc2gTS"

SERVICE_UUID = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
WRITE_UUID = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
NOTIFY_UUID = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"

MARK_LOCK = "1"
MARK_UNLOCK = "2"
MARK_FUEL_TANK = "5"
MARK_SEAT = "6"
MARK_HANDSHAKE = "7"


def aes128_ecb_encrypt(plain: bytes, key: bytes) -> bytes:
    key = (key + b"\x00" * 16)[:16]
    pad = 16 - (len(plain) % 16)
    plain = plain + bytes([pad]) * pad
    enc = Cipher(algorithms.AES(key), modes.ECB()).encryptor()
    return enc.update(plain) + enc.finalize()


def aes128_ecb_decrypt(cipher_text: bytes, key: bytes) -> bytes:
    key = (key + b"\x00" * 16)[:16]
    dec = Cipher(algorithms.AES(key), modes.ECB()).decryptor()
    out = dec.update(cipher_text) + dec.finalize()
    if out and 1 <= out[-1] <= 16:
        out = out[:-out[-1]]
    return out


def encrypt_payload(payload: str, pke_code: str, mcuid_hex: str, random_code_hex: str) -> str:
    """复刻 -[BLEViewModel sendMarkWithPkeCode:mcuid:mark:WithBlock:fail:]"""
    enc1 = aes128_ecb_encrypt(bytes.fromhex(mcuid_hex), TRANSPORT_KEY)
    # AES128Encrypt2: 用 randomCode 的前 4 字节异或密文第 12..16 字节
    buf = bytearray(enc1)
    rnd = bytes.fromhex(random_code_hex)
    for i in range(min(4, len(rnd), len(buf) - 12)):
        buf[12 + i] ^= rnd[i]
    enc2 = bytes(buf)

    pke_hex = payload.encode("utf-8").hex()
    if len(pke_hex) <= 15:
        pke_hex = pke_hex.ljust(16, "0")
    enc3 = aes128_ecb_encrypt(bytes.fromhex(pke_hex), enc2)
    return enc3.hex()


def command_frame(pke_code: str, mark: str, payload: str) -> str:
    return f"*BT,{pke_code},10,001,{mark},{payload}#"


def record_frame(pke_code: str, mark: str, param: str) -> str:
    return f"*BT,{pke_code},10,007,{mark},{param}#"


def handshake_frame(pke_code: str) -> str:
    return f"*BT,{pke_code},10,001,{MARK_HANDSHAKE}#"


@dataclass
class Response:
    pke: str
    channel: str
    args: list[str]

    @property
    def command(self) -> str:
        return self.channel


def parse_response(raw: str) -> Response | None:
    start = raw.find("*AT")
    end = raw.find("#", start + 1)
    if start < 0 or end < 0:
        return None
    body = raw[start:end + 1]
    body = body.replace("*AT", "").replace("#", "")
    parts = body.split(",")
    if len(parts) < 5:
        return None
    return Response(pke=parts[1], channel=parts[3], args=parts[4:])


def crc32(data: bytes) -> str:
    return f"{binascii.crc32(data) & 0xFFFFFFFF:08x}"


if __name__ == "__main__":
    pke = "PKE1234567890"
    mcuid = "a1b2c3d4e5f60718293a4b5c6d7e8f90"
    rnd = "1a2b3c4d"

    print("handshake :", handshake_frame(pke))
    payload = encrypt_payload(pke, pke, mcuid, rnd)
    print("payload   :", payload)
    print("lock frame:", command_frame(pke, MARK_LOCK, payload))

    # 固定测试向量, Swift 单测需一致
    vec = encrypt_payload("PKE1234567890", "PKE1234567890", mcuid, rnd)
    print("vector    :", vec)

    for raw in [
        f"*AT,{pke},10,008,1a2b3c4d#",
        f"*AT,{pke},10,001,1,1#",
        f"*AT,{pke},10,011,512#",
        "*AT,PKEX,10,1,2,3,4,5,6,7,8#",
    ]:
        print(raw, "->", parse_response(raw))
