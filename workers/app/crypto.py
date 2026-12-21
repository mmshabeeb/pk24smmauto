from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from app.config import settings


def decrypt_secret(payload: str) -> str:
    iv_hex, tag_hex, data_hex = payload.split(":")
    key = bytes.fromhex(settings.encryption_key)
    iv = bytes.fromhex(iv_hex)
    ciphertext = bytes.fromhex(data_hex) + bytes.fromhex(tag_hex)
    aesgcm = AESGCM(key)
    return aesgcm.decrypt(iv, ciphertext, None).decode("utf-8")
