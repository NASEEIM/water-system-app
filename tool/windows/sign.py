"""ختم نسخة الويندوز (Ed25519) في GitHub.
المفتاح الخاص من السر WINDOWS_SIGNING_KEY (PEM)، ما يكون على السيرفر.
الختم على بصمة الملف (sha256 hex)، والبرنامج يتأكد منه بالمفتاح العام المبني فيه.
الاستخدام: python sign.py <file>  → يطبع الختم base64
"""
import base64
import hashlib
import os
import sys

from cryptography.hazmat.primitives.serialization import load_pem_private_key

key = load_pem_private_key(os.environ["WINDOWS_SIGNING_KEY"].encode(), password=None)
h = hashlib.sha256()
with open(sys.argv[1], "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
sig = key.sign(h.hexdigest().encode())
print(base64.b64encode(sig).decode())
