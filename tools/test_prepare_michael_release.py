"""Unit tests for signed Michael release metadata preparation."""
import unittest
from prepare_michael_release import parse_signer_digest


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
