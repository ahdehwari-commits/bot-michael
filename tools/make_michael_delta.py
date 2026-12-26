"""Create MDEL1 from exact base and target APKs using smaller 4 KiB matches.

The stream format is shared with mobile/lib/services/michael_delta.dart:
MDEL1, then C (uint64 base offset, uint32 length) or A (uint32 length, bytes),
and E. All integers are big-endian. The workflow rejects a patch that is not
strictly smaller than the complete signed APK.
"""
import argparse
import hashlib
import pathlib
import struct

BLOCK = 4096
MAX_APK = 512 * 1024 * 1024

def digest(data):
    return hashlib.sha256(data).hexdigest()

def make(base_path, target_path, patch_path):
    base_path = pathlib.Path(base_path)
    target_path = pathlib.Path(target_path)
    patch_path = pathlib.Path(patch_path)
    if patch_path.exists():
        raise FileExistsError(patch_path)
    base = base_path.read_bytes()
    target = target_path.read_bytes()
    if not base or not target or len(base) > MAX_APK or len(target) > MAX_APK:
        raise ValueError("Invalid APK size")
    index = {}
    for offset in range(0, len(base) - BLOCK + 1, BLOCK):
        key = hashlib.sha256(base[offset:offset + BLOCK]).digest()
        index.setdefault(key, offset)
    try:
        with patch_path.open("xb") as out:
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
    except Exception:
        patch_path.unlink(missing_ok=True)
        raise
    return {
        "baseSha256": digest(base),
        "sha256": digest(target),
        "targetSize": len(target),
        "deltaSize": patch_path.stat().st_size,
    }

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("base")
    parser.add_argument("target")
    parser.add_argument("patch")
    args = parser.parse_args()
    print(make(args.base, args.target, args.patch))
