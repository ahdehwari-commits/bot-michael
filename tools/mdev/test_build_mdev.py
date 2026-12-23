import hashlib
import json
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

sys.path.insert(0, str(Path(__file__).parent))
import build_mdev


class MdevBuilderTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.key = Ed25519PrivateKey.generate()
        self.key_path = self.root / "publisher.pem"
        self.key_path.write_bytes(self.key.private_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PrivateFormat.PKCS8,
            encryption_algorithm=serialization.NoEncryption()))
        self.dex = self.root / "sample.dex"
        self.dex.write_bytes(b"dex\n035\x00" + b"\x00" * 64)
        self.output = self.root / "sample.mdev"

    def tearDown(self):
        self.temp.cleanup()

    def args(self):
        return type("Args", (), {
            "bundle_id": "org.example.bundle",
            "version": "1.0.0",
            "publisher_id": "org.example.publisher",
            "publisher_key_id": "test-key-1",
            "min_host_api": "1.3.0",
            "module_id": "org.example.module",
            "module_version": "1.0.0",
            "entrypoint": "org.example.module.EntryPoint",
            "dex": self.dex,
            "private_key": self.key_path,
            "output": self.output,
        })()

    def test_builds_signed_bundle_matching_installer_payload_contract(self):
        public_hex = build_mdev.build(self.args())
        with zipfile.ZipFile(self.output) as z:
            names = set(z.namelist())
            self.assertEqual(names, {
                "manifest.json", "checksums.json", "signature.ed25519",
                "modules/org.example.module/1.0.0/module.dex"})
            manifest_bytes = z.read("manifest.json")
            checksums_bytes = z.read("checksums.json")
            manifest = json.loads(manifest_bytes)
            checksums = json.loads(checksums_bytes)
            for name, digest in checksums.items():
                self.assertEqual(hashlib.sha256(z.read(name)).hexdigest(), digest)
            signature = z.read("signature.ed25519")
            self.assertEqual(len(signature), 64)
            public_bytes = bytes.fromhex(public_hex)
            self.assertEqual(public_bytes, self.key.public_key().public_bytes(
                encoding=serialization.Encoding.Raw,
                format=serialization.PublicFormat.Raw))
            self.key.public_key().verify(signature, manifest_bytes + b"\n" + checksums_bytes)
            self.assertEqual(manifest["nativeModules"][0]["dexPath"],
                             "modules/org.example.module/1.0.0/module.dex")

    def test_rejects_non_dex_payload(self):
        self.dex.write_bytes(b"not-a-dex")
        with self.assertRaisesRegex(ValueError, "DEX file"):
            build_mdev.build(self.args())

    def test_rejects_unsafe_identifier(self):
        args = self.args()
        args.module_id = "../escape"
        with self.assertRaisesRegex(ValueError, "module-id"):
            build_mdev.build(args)


if __name__ == "__main__":
    unittest.main()
