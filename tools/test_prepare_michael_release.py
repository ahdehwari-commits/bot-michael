"""Unit tests for signed Michael release metadata preparation."""
import unittest
import json
import tempfile
from pathlib import Path
from unittest.mock import patch
from prepare_michael_release import (parse_signer_digest, validate_base_identity, prepare_full_apk_metadata)


class BaseIdentityTests(unittest.TestCase):
    def test_accepts_exact_release_base_version_and_digest(self):
        digest = "c" * 64
        validate_base_identity(
            {"versionCode": 77}, digest, "77", digest, "Release 77 ARM64"
        )

    def test_accepts_arm64_split_version_code_offset(self):
        digest = "d" * 64
        validate_base_identity(
            {"versionCode": 2077}, digest, "2077", digest, "Release 77 ARM64"
        )

    def test_rejects_wrong_base_version(self):
        digest = "c" * 64
        with self.assertRaisesRegex(RuntimeError, "versionCode mismatch"):
            validate_base_identity(
                {"versionCode": 76}, digest, "77", digest, "Release 77 ARM64"
            )

    def test_rejects_wrong_base_digest(self):
        with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
            validate_base_identity(
                {"versionCode": 77}, "a" * 64, "77", "b" * 64, "Release 77 ARM64"
            )


class FullApkRepairManifestTests(unittest.TestCase):
    def test_writes_full_only_manifest_and_checks_all_three_signed_apks(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            apk_dir = root / "apks"
            output_dir = root / "out"
            apk_dir.mkdir()
            for name in ("app-release.apk", "app-arm64-v8a-release.apk",
                         "app-armeabi-v7a-release.apk"):
                (apk_dir / name).write_bytes(name.encode())

            infos = {
                "app-release.apk": {"package": "com.michael.robot.michael_mobile",
                                    "versionCode": 81, "versionName": "10.6.4"},
                "app-arm64-v8a-release.apk": {"package": "com.michael.robot.michael_mobile",
                                              "versionCode": 2081, "versionName": "10.6.4"},
                "app-armeabi-v7a-release.apk": {"package": "com.michael.robot.michael_mobile",
                                                "versionCode": 1081, "versionName": "10.6.4"},
            }
            with patch("prepare_michael_release.tool_path", side_effect=lambda sdk, name: Path(name)):
                with patch("prepare_michael_release.apk_info",
                           side_effect=lambda tool, apk: infos[apk.name]):
                    with patch("prepare_michael_release.signer_digest", return_value="a" * 64):
                        metadata = prepare_full_apk_metadata(
                            apk_dir=apk_dir, output_dir=output_dir,
                            repository="owner/repo", run_number="100",
                            sdk_root=root, expected_name="10.6.4", expected_code=81,
                        )

            self.assertEqual(metadata["versionCode"], 81)
            self.assertEqual(metadata["updateMode"], "full-apk-repair")
            self.assertNotIn("deltaUrl", metadata)
            self.assertNotIn("baseVersionCode", metadata)
            self.assertEqual(set(metadata["variants"]), {"arm64-v8a", "armeabi-v7a"})
            for variant in metadata["variants"].values():
                self.assertNotIn("deltaUrl", variant)
                self.assertTrue(variant["apkUrl"].endswith(".apk"))
            saved = json.loads((output_dir / "michael-update.json").read_text())
            self.assertEqual(saved, metadata)

class SignerDigestTests(unittest.TestCase):
    def test_reads_apksigner_certificate_digest_from_stdout(self):
        digest = "a" * 64
        output = "Signer #1 certificate SHA-256 digest: " + digest + chr(10)
        self.assertEqual(parse_signer_digest(output), digest)

    def test_reads_digest_with_case_and_spacing_variations(self):
        digest = "B" * 64
        output = "signer #2 certificate sha-256 digest:   " + digest + chr(13) + chr(10)
        self.assertEqual(parse_signer_digest(output), digest.lower())

    def test_rejects_missing_or_truncated_digest(self):
        with self.assertRaises(ValueError):
            parse_signer_digest("Verifies" + chr(10) + "Number of signers: 1")
        with self.assertRaises(ValueError):
            parse_signer_digest("Signer #1 certificate SHA-256 digest: abc123")


if __name__ == "__main__":
    unittest.main()
