#!/usr/bin/env python3
"""Build an offline-signed Michael .mdev bundle (Ed25519)."""
from __future__ import annotations
import argparse, hashlib, json, re, sys, zipfile
from pathlib import Path
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

ID_RE = re.compile(r"^[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+){1,}$")
SEMVER_RE = re.compile(r"^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$")
MAX_DEX, MAX_BUNDLE = 32 * 1024 * 1024, 64 * 1024 * 1024

def require_id(value, field):
    if not ID_RE.fullmatch(value):
        raise ValueError(f"{field} must contain at least two safe identifier segments")
    return value

def require_version(value, field):
    if not SEMVER_RE.fullmatch(value):
        raise ValueError(f"{field} must be semantic version X.Y.Z")
    return value

def load_key(path):
    key = serialization.load_pem_private_key(path.read_bytes(), password=None)
    if not isinstance(key, Ed25519PrivateKey):
        raise ValueError("Signing key must be an unencrypted Ed25519 PEM private key")
    return key

def build(args):
    require_id(args.bundle_id, "bundle-id")
    require_id(args.publisher_id, "publisher-id")
    require_id(args.module_id, "module-id")
    for value, label in ((args.version, "bundle version"),
                         (args.min_host_api, "minimum host API"),
                         (args.module_version, "module version")):
        require_version(value, label)
    if not re.fullmatch(r"[A-Za-z_$][A-Za-z0-9_$.]*", args.entrypoint):
        raise ValueError("entrypoint must be a fully qualified Java class name")
    if not args.publisher_key_id or len(args.publisher_key_id) > 128:
        raise ValueError("publisher-key-id must contain 1..128 characters")
    if not args.dex.is_file() or args.dex.suffix.lower() != ".dex":
        raise ValueError("DEX input must be an existing .dex file")
    dex = args.dex.read_bytes()
    if not dex or len(dex) > MAX_DEX or not dex.startswith(b"dex\n"):
        raise ValueError("DEX file has invalid size or magic header")

    dex_path = f"modules/{args.module_id}/{args.module_version}/module.dex"
    manifest = {
        "schemaVersion": 1, "bundleId": args.bundle_id, "version": args.version,
        "publisherId": args.publisher_id, "publisherKeyId": args.publisher_key_id,
        "minHostApi": args.min_host_api,
        "nativeModules": [{
            "id": args.module_id, "version": args.module_version,
            "entrypoint": args.entrypoint, "dexPath": dex_path,
            "sha256": hashlib.sha256(dex).hexdigest()
        }]
    }
    manifest_bytes = (json.dumps(manifest, ensure_ascii=False, separators=(",", ":")) + "\n").encode()
    payloads = {"manifest.json": manifest_bytes, dex_path: dex}
    checksums = {name: hashlib.sha256(data).hexdigest() for name, data in sorted(payloads.items())}
    checksums_bytes = (json.dumps(checksums, sort_keys=True, separators=(",", ":")) + "\n").encode()
    key = load_key(args.private_key)
    signature = key.sign(manifest_bytes + b"\n" + checksums_bytes)
    public_key = key.public_key().public_bytes(
        encoding=serialization.Encoding.Raw,
        format=serialization.PublicFormat.Raw).hex()

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(args.output, "w", compression=zipfile.ZIP_STORED) as z:
        for name, data in sorted(payloads.items()):
            info = zipfile.ZipInfo(name, date_time=(2020, 1, 1, 0, 0, 0))
            info.compress_type, info.external_attr = zipfile.ZIP_STORED, 0o100644 << 16
            z.writestr(info, data)
        for name, data in (("checksums.json", checksums_bytes), ("signature.ed25519", signature)):
            info = zipfile.ZipInfo(name, date_time=(2020, 1, 1, 0, 0, 0))
            info.compress_type, info.external_attr = zipfile.ZIP_STORED, 0o100644 << 16
            z.writestr(info, data)
    if args.output.stat().st_size > MAX_BUNDLE:
        args.output.unlink(missing_ok=True)
        raise ValueError(f"Bundle exceeds {MAX_BUNDLE} bytes")
    return public_key

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--private-key", type=Path, required=True)
    p.add_argument("--dex", type=Path, required=True)
    p.add_argument("--output", type=Path, required=True)
    p.add_argument("--bundle-id", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--publisher-id", required=True)
    p.add_argument("--publisher-key-id", required=True)
    p.add_argument("--min-host-api", default="1.3.0")
    p.add_argument("--module-id", required=True)
    p.add_argument("--module-version", required=True)
    p.add_argument("--entrypoint", required=True)
    try:
        args = p.parse_args()
        public_key = build(args)
        print(f"Created: {args.output}")
        print(f"Publisher public key (hex): {public_key}")
        print("Keep the private key offline. Share only the public key.")
        return 0
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

if __name__ == "__main__":
    raise SystemExit(main())
