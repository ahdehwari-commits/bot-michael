"""Round-trip and size regression tests for the MDEL1 APK delta generator."""
import hashlib
import pathlib
import struct
import tempfile
import unittest

from make_michael_delta import make


def apply_patch(base: bytes, patch: bytes) -> bytes:
    stream = memoryview(patch)
    if bytes(stream[:5]) != b"MDEL1":
        raise AssertionError("bad MDEL1 header")
    cursor = 5
    output = bytearray()
    while cursor < len(stream):
        operation = stream[cursor]
        cursor += 1
        if operation == ord("E"):
            if cursor != len(stream):
                raise AssertionError("trailing patch data")
            return bytes(output)
        if operation == ord("C"):
            offset, length = struct.unpack_from(">QI", stream, cursor)
            cursor += 12
            output.extend(base[offset:offset + length])
        elif operation == ord("A"):
            (length,) = struct.unpack_from(">I", stream, cursor)
            cursor += 4
            output.extend(stream[cursor:cursor + length])
            cursor += length
        else:
            raise AssertionError("unknown MDEL1 operation")
    raise AssertionError("missing MDEL1 terminator")


class DeltaGeneratorTests(unittest.TestCase):
    def test_insert_and_change_resynchronizes_chunks_and_round_trips(self):
        base = bytes((i * 131 + (i // 97) * 17) & 255 for i in range(700_000))
        target = base[:280_000] + b"MICHAEL-DELTA-INSERTION" * 19 + base[280_000:]
        target = target[:510_000] + b"CHANGED-BYTES" * 11 + target[510_143:]
        with tempfile.TemporaryDirectory() as temporary:
            root = pathlib.Path(temporary)
            base_path = root / "base.apk"
            target_path = root / "target.apk"
            patch_path = root / "update.mdel"
            base_path.write_bytes(base)
            target_path.write_bytes(target)
            metadata = make(base_path, target_path, patch_path)
            patch = patch_path.read_bytes()
            self.assertEqual(apply_patch(base, patch), target)
            self.assertEqual(metadata["baseSha256"], hashlib.sha256(base).hexdigest())
            self.assertEqual(metadata["sha256"], hashlib.sha256(target).hexdigest())
            self.assertEqual(metadata["deltaSize"], len(patch))
            self.assertLess(len(patch), len(target))


if __name__ == "__main__":
    unittest.main()
