"""Create MDEL1 from exact base and target APKs. No signing or installation."""
import argparse
import hashlib
import pathlib
import struct

BLOCK = 65536

def digest(data):
    return hashlib.sha256(data).hexdigest()

def make(base_path, target_path, patch_path):
    base = pathlib.Path(base_path).read_bytes()
    target = pathlib.Path(target_path).read_bytes()
    if not base or not target or len(target) > 512 * 1024 * 1024:
        raise ValueError("Invalid APK size")
    index = {}
    for offset in range(0, len(base) - BLOCK + 1, BLOCK):
        key = hashlib.sha256(base[offset:offset + BLOCK]).digest()
        index.setdefault(key, offset)
    with open(patch_path, "xb") as out:
        out.write(b"MDEL1")
        literal = bytearray()
        def flush():
            if literal:
                out.write(b"A" + struct.pack(">I", len(literal)) + literal)
                literal.clear()
        for pos in range(0, len(target), BLOCK):
            chunk = target[pos:pos + BLOCK]
            offset = index.get(hashlib.sha256(chunk).digest()) if len(chunk) == BLOCK else None
            if offset is not None:
                flush()
                out.write(b"C" + struct.pack(">QI", offset, len(chunk)))
            else:
                literal.extend(chunk)
                if len(literal) >= BLOCK * 16:
                    flush()
        flush()
        out.write(b"E")
    return {"baseSha256": digest(base), "sha256": digest(target),
            "targetSize": len(target), "deltaSize": pathlib.Path(patch_path).stat().st_size}

if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("base")
    p.add_argument("target")
    p.add_argument("patch")
    args = p.parse_args()
    print(make(args.base, args.target, args.patch))
