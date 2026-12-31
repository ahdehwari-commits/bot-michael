"""Prepare signed universal and per-ABI Michael Release updates.

This script is deliberately separate from the workflow YAML so the release
selection, signing, digest, version and strict delta-size checks are testable.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
from pathlib import Path
from typing import Any

from make_michael_delta import make

ABIS = ("arm64-v8a", "armeabi-v7a")
RELEASE_PREFIX = "michael-android-release-"


def run(args: list[str], *, capture: bool = False) -> str:
    result = subprocess.run(
        args,
        check=True,
        text=True,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.PIPE if capture else None,
    )
    return result.stdout if capture else ""


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def release_tags(repository: str) -> list[str]:
    raw = run([
        "gh", "release", "list", "--repo", repository, "--limit", "50",
        "--json", "tagName,isDraft",
    ], capture=True)
    records = json.loads(raw)
    return [
        item["tagName"] for item in records
        if not item.get("isDraft") and item.get("tagName", "").startswith(RELEASE_PREFIX)
    ]


def download_asset(repository: str, tag: str, asset: str, destination: Path) -> Path | None:
    if destination.exists():
        shutil.rmtree(destination)
    destination.mkdir(parents=True, exist_ok=True)
    result = subprocess.run(
        ["gh", "release", "download", tag, "--repo", repository,
         "--pattern", asset, "--dir", str(destination)],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    candidate = destination / asset
    if result.returncode != 0 or not candidate.is_file():
        return None
    return candidate


def tool_path(sdk_root: Path, name: str) -> Path:
    matches = sorted((sdk_root / "build-tools").glob(f"*/{name}"))
    if not matches:
        raise RuntimeError(f"Android SDK tool not found: {name}")
    return matches[-1]


def apk_info(aapt: Path, apk: Path) -> dict[str, Any]:
    output = run([str(aapt), "dump", "badging", str(apk)], capture=True)
    match = re.search(
        r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']*)'",
        output,
    )
    if not match:
        raise RuntimeError(f"Could not read package/version metadata: {apk}")
    return {
        "package": match.group(1),
        "versionCode": int(match.group(2)),
        "versionName": match.group(3),
    }


def validate_base_identity(
    info: dict[str, Any],
    actual_sha256: str,
    expected_version_code: str,
    expected_sha256: str,
    label: str,
) -> None:
    if info["versionCode"] != int(expected_version_code):
        raise RuntimeError(
            f"{label} versionCode mismatch: expected {expected_version_code}, "
            f"got {info['versionCode']}"
        )
    if actual_sha256.lower() != expected_sha256.lower():
        raise RuntimeError(
            f"{label} SHA-256 mismatch: expected {expected_sha256}, got {actual_sha256}"
        )


def parse_signer_digest(output: str) -> str:
    patterns = (
        r"Signer #\d+ certificate SHA-256 digest:\s*([0-9a-f]{64})",
        r"certificate SHA-256 digest:\s*([0-9a-f]{64})",
    )
    for pattern in patterns:
        match = re.search(pattern, output, re.IGNORECASE)
        if match:
            return match.group(1).lower()
    raise ValueError(
        f"Android signer SHA-256 digest not found in apksigner output: {output[-1200:]}"
    )


def signer_digest(apksigner: Path, apk: Path) -> str:
    run([str(apksigner), "verify", "--verbose", str(apk)])
    result = subprocess.run(
        [str(apksigner), "verify", "--print-certs", str(apk)],
        check=True,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    return parse_signer_digest(result.stdout)


def require_same_signer(apksigner: Path, base: Path, target: Path) -> None:
    base_digest = signer_digest(apksigner, base)
    target_digest = signer_digest(apksigner, target)
    print(f"Signer SHA-256 {base.name}: {base_digest}")
    print(f"Signer SHA-256 {target.name}: {target_digest}")
    if base_digest != target_digest:
        raise RuntimeError(f"Signing certificate mismatch: {base.name} -> {target.name}")


def build_delta(
    *,
    base: Path,
    target: Path,
    patch: Path,
    aapt: Path,
    apksigner: Path,
) -> dict[str, Any]:
    require_same_signer(apksigner, base, target)
    base_info = apk_info(aapt, base)
    target_info = apk_info(aapt, target)
    if base_info["package"] != target_info["package"]:
        raise RuntimeError("Base and target APK package IDs differ")
    if target_info["versionCode"] <= base_info["versionCode"]:
        raise RuntimeError("Target versionCode must exceed base versionCode")

    generated = make(base, target, patch)
    patch_size = patch.stat().st_size
    apk_size = target.stat().st_size
    if generated.get("deltaSize") != patch_size:
        patch.unlink(missing_ok=True)
        raise RuntimeError("Delta generator size report does not match the output file")
    result = {
        "baseVersionCode": base_info["versionCode"],
        "baseSha256": sha256_file(base),
        "sha256": sha256_file(target),
        "apkSize": apk_size,
        "targetSize": apk_size,
        "targetVersionCode": target_info["versionCode"],
        "targetVersionName": target_info["versionName"],
        "deltaAvailable": patch_size < apk_size,
    }
    if patch_size < apk_size:
        result.update({
            "deltaSha256": sha256_file(patch),
            "deltaSize": patch_size,
        })
    else:
        patch.unlink(missing_ok=True)
        print(
            f"NO DELTA {target.name}: generated patch {patch_size} bytes is not "
            f"smaller than the full APK ({apk_size} bytes); full APK fallback retained."
        )
    return result


def prepare_full_apk_metadata(
    *, apk_dir: Path, output_dir: Path, repository: str, run_number: str,
    sdk_root: Path, expected_name: str, expected_code: int,
) -> dict[str, Any]:
    """Create a full-APK-only manifest for the one-time updater repair release."""
    apksigner = tool_path(sdk_root, "apksigner")
    aapt = tool_path(sdk_root, "aapt")
    targets = {
        "universal": ("app-release.apk", expected_code),
        "arm64-v8a": ("app-arm64-v8a-release.apk", expected_code + 2000),
        "armeabi-v7a": ("app-armeabi-v7a-release.apk", expected_code + 1000),
    }
    package_name = None
    release_signer = None
    records: dict[str, dict[str, Any]] = {}
    for abi, (asset, wanted_code) in targets.items():
        apk = apk_dir / asset
        if not apk.is_file() or apk.stat().st_size <= 0:
            raise RuntimeError(f"Missing signed Release APK: {asset}")
        info = apk_info(aapt, apk)
        if info["versionCode"] != wanted_code or info["versionName"] != expected_name:
            raise RuntimeError(
                f"{asset} version mismatch: expected {expected_name}+{wanted_code}, "
                f"got {info['versionName']}+{info['versionCode']}"
            )
        if package_name is None:
            package_name = info["package"]
        elif info["package"] != package_name:
            raise RuntimeError(f"Package ID mismatch in {asset}")
        current_signer = signer_digest(apksigner, apk)
        if release_signer is None:
            release_signer = current_signer
        elif current_signer != release_signer:
            raise RuntimeError(f"Persistent signing certificate mismatch in {asset}")
        records[abi] = {
            "versionCode": wanted_code,
            "versionName": expected_name,
            "apkUrl": (
                f"https://github.com/{repository}/releases/download/"
                f"{RELEASE_PREFIX}{run_number}/{asset}"
            ),
            "sha256": sha256_file(apk),
            "apkSize": apk.stat().st_size,
        }

    metadata = {
        "versionCode": expected_code,
        "versionName": expected_name,
        "sha256": records["universal"]["sha256"],
        "apkSize": records["universal"]["apkSize"],
        "apkUrl": records["universal"]["apkUrl"],
        "updateMode": "full-apk-repair",
        "variants": {abi: records[abi] for abi in ABIS},
    }
    output_dir.mkdir(parents=True, exist_ok=True)
    with (output_dir / "michael-update.json").open("w", encoding="utf-8") as output:
        json.dump(metadata, output, ensure_ascii=False, indent=2)
        output.write("\n")
    print("PASS: full APK repair manifest; all three package identities, versions, hashes and signer verified; no delta advertised.")
    return metadata

def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apk-dir", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--temp-dir", required=True, type=Path)
    args = parser.parse_args()

    repository = os.environ.get("GITHUB_REPOSITORY", "")
    run_number = os.environ.get("GITHUB_RUN_NUMBER", "")
    sdk_root = Path(os.environ.get("ANDROID_SDK_ROOT", ""))
    if not repository or not run_number or not sdk_root.is_dir():
        raise RuntimeError("GITHUB_REPOSITORY, GITHUB_RUN_NUMBER and ANDROID_SDK_ROOT are required")

    pubspec = Path("mobile/pubspec.yaml").read_text(encoding="utf-8")
    version_line = next(line for line in pubspec.splitlines() if line.startswith("version:"))
    version_value = version_line.split(":", 1)[1].split("#", 1)[0].strip()
    if "+" not in version_value:
        raise RuntimeError("mobile/pubspec.yaml version must include a numeric build code")
    expected_name, expected_code_text = version_value.rsplit("+", 1)
    if not expected_code_text.isdigit():
        raise RuntimeError("mobile/pubspec.yaml versionCode must be numeric")
    expected_code = int(expected_code_text)

    # Release 81 is full-APK-only so old installations can install the downloader repair.
    if expected_code == 81 or os.environ.get("MICHAEL_FORCE_FULL_APK") == "1":
        prepare_full_apk_metadata(
            apk_dir=args.apk_dir, output_dir=args.output_dir,
            repository=repository, run_number=run_number, sdk_root=sdk_root,
            expected_name=expected_name, expected_code=expected_code,
        )
        return

    tags = release_tags(repository)
    requested_base_tag = os.environ.get("MICHAEL_BASE_RELEASE_TAG", "").strip()
    if requested_base_tag:
        if requested_base_tag not in tags:
            raise RuntimeError(
                f"Requested base release does not exist: {requested_base_tag}"
            )
        # Pin the differential base to the user's installed release instead of
        # silently selecting a newer release that cannot patch that installation.
        tags = [requested_base_tag]
    if not tags:
        raise RuntimeError("No previous signed Michael Android release was found")

    args.temp_dir.mkdir(parents=True, exist_ok=True)
    base_tag = ""
    universal_base = None
    for candidate_tag in tags:
        universal_base = download_asset(
            repository, candidate_tag, "app-release.apk",
            args.temp_dir / f"universal-{candidate_tag}",
        )
        if universal_base:
            base_tag = candidate_tag
            break
    if universal_base is None:
        raise RuntimeError("No previous universal APK exists for legacy updater compatibility")

    apksigner = tool_path(sdk_root, "apksigner")
    aapt = tool_path(sdk_root, "aapt")

    expected_base_version = os.environ.get("MICHAEL_BASE_VERSION_CODE", "").strip()
    expected_universal_sha = os.environ.get("MICHAEL_BASE_UNIVERSAL_SHA256", "").strip()
    expected_abi_shas = {
        "arm64-v8a": os.environ.get("MICHAEL_BASE_ARM64_SHA256", "").strip(),
        "armeabi-v7a": os.environ.get("MICHAEL_BASE_ARM32_SHA256", "").strip(),
    }
    if requested_base_tag:
        required = {
            "MICHAEL_BASE_VERSION_CODE": expected_base_version,
            "MICHAEL_BASE_UNIVERSAL_SHA256": expected_universal_sha,
            "MICHAEL_BASE_ARM64_SHA256": expected_abi_shas["arm64-v8a"],
            "MICHAEL_BASE_ARM32_SHA256": expected_abi_shas["armeabi-v7a"],
        }
        missing = [name for name, value in required.items() if not value]
        if missing:
            raise RuntimeError(
                "Pinned Release base requires exact version and SHA-256 values: "
                + ", ".join(missing)
            )
        validate_base_identity(
            apk_info(aapt, universal_base),
            sha256_file(universal_base),
            expected_base_version,
            expected_universal_sha,
            f"{base_tag} universal base",
        )
    expected_code = expected_code_text
    tag = RELEASE_PREFIX + run_number
    args.output_dir.mkdir(parents=True, exist_ok=True)

    universal_target = args.apk_dir / "app-release.apk"
    if not universal_target.is_file():
        raise RuntimeError("Universal Release APK is missing")
    universal_patch = args.temp_dir / "michael-update.mdel"
    universal = build_delta(
        base=universal_base, target=universal_target, patch=universal_patch,
        aapt=aapt, apksigner=apksigner,
    )
    if (
        str(universal["targetVersionName"]) != expected_name
        or str(universal["targetVersionCode"]) != expected_code
    ):
        raise RuntimeError("Built universal APK version does not match mobile/pubspec.yaml")
    universal_delta_output = args.output_dir / "michael-update.mdel"
    universal_delta_output.unlink(missing_ok=True)
    if universal["deltaAvailable"]:
        shutil.copy2(universal_patch, universal_delta_output)

    variants: dict[str, dict[str, Any]] = {}
    for abi in ABIS:
        asset = f"app-{abi}-release.apk"
        target = args.apk_dir / asset
        if not target.is_file():
            raise RuntimeError(f"Missing ABI APK: {asset}")

        # Use the exact split APK as the next base only when the latest release
        # itself contains a universal asset. During first migration, the old
        # installed app is universal, so use that exact universal base instead.
        base = universal_base
        if base_tag == tags[0]:
            split_base = download_asset(
                repository, base_tag, asset, args.temp_dir / f"base-{abi}",
            )
            if split_base is not None:
                if expected_base_version:
                    validate_base_identity(
                        apk_info(aapt, split_base),
                        sha256_file(split_base),
                        str(int(expected_base_version) + (2000 if abi == "arm64-v8a" else 1000)),
                        expected_abi_shas[abi],
                        f"{base_tag} {abi} base",
                    )
                base = split_base
            elif expected_base_version:
                raise RuntimeError(
                    f"Pinned Release {base_tag} is missing its exact {abi} base APK"
                )

        patch = args.temp_dir / f"michael-update-{abi}.mdel"
        delta = build_delta(
            base=base, target=target, patch=patch, aapt=aapt, apksigner=apksigner,
        )
        expected_variant_code = int(expected_code) + (2000 if abi == "arm64-v8a" else 1000)
        if (
            delta["targetVersionCode"] != expected_variant_code
            or delta["targetVersionName"] != universal["targetVersionName"]
        ):
            raise RuntimeError(
                f"{abi} APK version mismatch: expected versionCode {expected_variant_code}, "
                f"got {delta['targetVersionCode']}"
            )
        delta_output = args.output_dir / f"michael-update-{abi}.mdel"
        delta_output.unlink(missing_ok=True)
        variant = {
            "versionCode": delta["targetVersionCode"],
            "versionName": delta["targetVersionName"],
            "apkUrl": f"https://github.com/{repository}/releases/download/{tag}/{asset}",
            "sha256": delta["sha256"],
            "apkSize": delta["apkSize"],
            "baseReleaseTag": base_tag,
        }
        if delta["deltaAvailable"]:
            shutil.copy2(patch, delta_output)
            variant.update({
                "baseVersionCode": delta["baseVersionCode"],
                "baseSha256": delta["baseSha256"],
                "deltaUrl": f"https://github.com/{repository}/releases/download/{tag}/michael-update-{abi}.mdel",
                "deltaSha256": delta["deltaSha256"],
                "deltaSize": delta["deltaSize"],
                "targetSize": delta["targetSize"],
            })
            print(
                f"PASS {abi}: delta {delta['deltaSize']} bytes / "
                f"APK {delta['apkSize']} bytes (base {base.name})"
            )
        else:
            print(f"PASS {abi}: full APK fallback; no oversized delta will be published.")
        variants[abi] = variant

    metadata = {
        "versionCode": universal["targetVersionCode"],
        "versionName": universal["targetVersionName"],
        "sha256": universal["sha256"],
        "apkSize": universal["apkSize"],
        "apkUrl": f"https://github.com/{repository}/releases/download/{tag}/app-release.apk",
        "baseReleaseTag": base_tag,
        "variants": variants,
    }
    if universal["deltaAvailable"]:
        metadata.update({
            "baseVersionCode": universal["baseVersionCode"],
            "baseSha256": universal["baseSha256"],
            "deltaUrl": f"https://github.com/{repository}/releases/download/{tag}/michael-update.mdel",
            "deltaSha256": universal["deltaSha256"],
            "deltaSize": universal["deltaSize"],
            "targetSize": universal["targetSize"],
        })
    if set(variants) != set(ABIS):
        raise RuntimeError("Both ARM architectures must have complete update packages")
    with (args.output_dir / "michael-update.json").open("w", encoding="utf-8") as output:
        json.dump(metadata, output, ensure_ascii=False, indent=2)
        output.write("\n")

    if universal["deltaAvailable"]:
        print(
            f"PASS universal: delta {universal['deltaSize']} bytes / "
            f"APK {universal['apkSize']} bytes (base {base_tag})"
        )
    else:
        print("PASS universal: full APK fallback; no oversized delta will be published.")


if __name__ == "__main__":
    main()
