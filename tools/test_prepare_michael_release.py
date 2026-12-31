"""Unit tests for signed Michael release metadata preparation."""
import unittest
from prepare_michael_release import parse_signer_digest, validate_base_identity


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
