"""Create MDEL1 from exact APKs using content-defined chunking.

A 31-byte buzhash rolling window makes chunk boundaries independent of absolute
file offsets. This allows unchanged ZIP entries to be reused even when an
earlier entry grows or shrinks. The Dart applier consumes the same MDEL1 stream.
"""
import argparse
import hashlib
import pathlib
import struct

WINDOW = 31
MIN_CHUNK = 2048
AVG_BITS = 13
MAX_CHUNK = 32768
MAX_APK = 512 * 1024 * 1024
MASK32 = 0xFFFFFFFF
BOUNDARY_MASK = (1 << AVG_BITS) - 1
GEAR = [
    int.from_bytes(hashlib.sha256(bytes([value])).digest()[:4], "big")
    for value in range(256)
]

def _rol32(value, count):
    count %= 32
    if count == 0:
        return value & MASK32
    return ((value << count) | (value >> (32 - count))) & MASK32

def digest(data):
    return hashlib.sha256(data).hexdigest()

def content_chunks(data):
    ring = bytearray(WINDOW)
    filled = 0
    ring_pos = 0
    rolling = 0
    chunk_start = 0

    for pos, byte in enumerate(data):
        old = ring[ring_pos]
        ring[ring_pos] = byte
        ring_pos = (ring_pos + 1) % WINDOW
        if filled < WINDOW:
            filled += 1
            rolling = _rol32(rolling, 1) ^ GEAR[byte]
        else:
            rolling = (_rol32(rolling, 1) ^ GEAR[byte] ^
                       _rol32(GEAR[old], WINDOW))
        chunk_size = pos - chunk_start + 1
        if (chunk_size >= MIN_CHUNK and
                ((rolling & BOUNDARY_MASK) == 0 or chunk_size >= MAX_CHUNK)):
            yield chunk_start, data[chunk_start:pos + 1]
            chunk_start = pos + 1

    if chunk_start < len(data):
        yield chunk_start, data[chunk_start:]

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
    for offset, chunk in content_chunks(base):
        if len(chunk) >= 1024:
            index.setdefault(hashlib.sha256(chunk).digest(), (offset, len(chunk)))

    try:
        with patch_path.open("xb") as output:
            output.write(b"MDEL1")
            literal = bytearray()

            def flush_literals():
                if literal:
                    output.write(b"A" + struct.pack(">I", len(literal)) + literal)
                    literal.clear()

            for _, chunk in content_chunks(target):
                match = index.get(hashlib.sha256(chunk).digest()) if len(chunk) >= 1024 else None
                if match is not None:
                    offset, length = match
                    if length == len(chunk) and base[offset:offset + length] == chunk:
                        flush_literals()
                        output.write(b"C" + struct.pack(">QI", offset, length))
                        continue
                literal.extend(chunk)
                if len(literal) >= MAX_CHUNK * 16:
                    flush_literals()

            flush_literals()
            output.write(b"E")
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
