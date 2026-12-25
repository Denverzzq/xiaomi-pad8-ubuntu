#!/usr/bin/env python3
"""Append an unsigned AVB 1.0 hash footer (algorithm NONE) matching skyward-pack/src/avb.rs & avbtool 1.4.0."""
import argparse
import hashlib
import struct
from pathlib import Path

BLOCK = 4096
FOOTER_LEN = 64
HEADER_LEN = 256
TAG_HASH = 2
RELEASE = b"skyward-pack"


def hash_descriptor(image_size: int, partition: str, salt: bytes, digest: bytes) -> bytes:
    alg = b"sha256".ljust(32, b"\x00")
    part_b = partition.encode("ascii")
    body = bytearray()
    body += struct.pack(">QQQ", TAG_HASH, 0, image_size)
    body += alg
    body += struct.pack(">IIII", len(part_b), len(salt), len(digest), 0)
    body += b"\x00" * 60
    body += part_b + salt + digest
    rem = len(body) % 8
    if rem:
        body += b"\x00" * (8 - rem)
    following = len(body) - 16
    body[8:16] = struct.pack(">Q", following)
    return bytes(body)


def build_vbmeta(descriptors: bytes, rollback_index: int) -> bytes:
    aux = ((len(descriptors) + 63) // 64) * 64
    v = bytearray()
    v += b"AVB0"
    v += struct.pack(">II", 1, 0)
    v += struct.pack(">QQ", 0, aux)
    v += struct.pack(">I", 0)  # algorithm = NONE
    n = len(descriptors)
    fields = (0, 0, 0, 0, n, 0, n, 0, 0, n, rollback_index)
    v += struct.pack(">11Q", *fields)
    v += struct.pack(">II", 0, 0)  # flags + 4 zero bytes
    v += RELEASE
    v += b"\x00" * (HEADER_LEN - len(v))
    v += descriptors
    v += b"\x00" * (HEADER_LEN + aux - len(v))
    return bytes(v)


def footed(image: bytes, partition: str, partition_size: int, salt: bytes, rollback_index: int) -> bytes:
    digest = hashlib.sha256(salt + image).digest()
    vb = build_vbmeta(hash_descriptor(len(image), partition, salt, digest), rollback_index)
    offset = ((len(image) + BLOCK - 1) // BLOCK) * BLOCK
    end = offset + ((len(vb) + BLOCK - 1) // BLOCK) * BLOCK
    if end + BLOCK > partition_size:
        raise ValueError(f"{len(image)}-byte image + vbmeta does not fit in {partition_size}-byte {partition}")
    out = bytearray(partition_size)
    out[0 : len(image)] = image
    out[offset : offset + len(vb)] = vb
    footer_off = partition_size - FOOTER_LEN
    footer = struct.pack(">4sIIQQQ", b"AVBf", 1, 0, len(image), offset, len(vb))
    out[footer_off : footer_off + len(footer)] = footer
    return bytes(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--in", dest="inp", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--partition", required=True)
    ap.add_argument("--partition-size", type=int, required=True)
    ap.add_argument("--rollback-index", type=int, required=True)
    ap.add_argument("--self-test", type=Path, help="Verify byte-for-byte against skyward-pack avb-footer-4096.bin")
    a = ap.parse_args()
    if a.self_test:
        got = footed(b"S" * 4096, "recovery", 81920, b"\x5a" * 32, 0)
        exp = a.self_test.read_bytes()
        assert got == exp, "AVB footer self-test mismatch!"
        print("SELF-TEST PASSED: 100% byte-for-byte identical to avbtool 1.4.0 / skyward-pack!")
    img = a.inp.read_bytes()
    salt = hashlib.sha256(img).digest()
    out = footed(img, a.partition, a.partition_size, salt, a.rollback_index)
    a.out.write_bytes(out)
    print(f"Wrote {a.out} ({len(out):,} bytes, orig={len(img):,}, part={a.partition}, rb={a.rollback_index})")


if __name__ == "__main__":
    main()
