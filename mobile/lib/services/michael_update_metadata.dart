import 'package:flutter/foundation.dart';

/// Validates the signed-release metadata used by Michael's on-device updater.
/// A delta is accepted only when every base/patch/target field is present and
/// the patch is strictly smaller than the full APK.
@immutable
class MichaelUpdateMetadata {
  final int versionCode;
  final String versionName;
  final String sha256;
  final Uri apkUri;
  final int? apkSize;
  final int? baseVersionCode;
  final String? baseSha256;
  final Uri? deltaUri;
  final String? deltaSha256;
  final int? deltaSize;
  final int? targetSize;

  const MichaelUpdateMetadata._({
    required this.versionCode,
    required this.versionName,
    required this.sha256,
    required this.apkUri,
    this.apkSize,
    this.baseVersionCode,
    this.baseSha256,
    this.deltaUri,
    this.deltaSha256,
    this.deltaSize,
    this.targetSize,
  });

  static bool _validHash(Object? value) =>
      value is String && RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(value);

  static Uri _httpsUri(Object? value, String field) {
    if (value is! String) throw FormatException('Invalid $field');
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasFragment) {
      throw FormatException('Invalid $field');
    }
    return uri;
  }

  factory MichaelUpdateMetadata.parse(Map<String, dynamic> json, {String? abi}) {
    final variants = json['variants'];
    if (variants != null) {
      if (variants is! Map) {
        throw const FormatException('Invalid architecture variants');
      }
      // Never install a package built for another CPU ABI.
      if (abi == null || variants[abi] is! Map) {
        throw const FormatException('No signed update package exists for this device ABI');
      }
      final variant = Map<String, dynamic>.from(variants[abi] as Map);
      if (variant['versionCode'] is! int || (variant['versionCode'] as int) < 1) {
        throw const FormatException('ABI package is missing its exact Android versionCode');
      }
      final resolved = Map<String, dynamic>.from(json);
      // A universal delta is never valid for an ABI-specific target. Remove
      // inherited delta fields and restore them only from the selected variant.
      for (final key in const [
        'baseVersionCode', 'baseSha256', 'deltaUrl',
        'deltaSha256', 'deltaSize', 'targetSize',
      ]) {
        resolved.remove(key);
      }
      resolved.addAll(variant);
      json = resolved;
    }
    final code = json['versionCode'];
    final name = json['versionName'];
    final hash = json['sha256'];
    if (code is! int || code < 1 ||
        name is! String || name.trim().isEmpty ||
        !_validHash(hash)) {
      throw const FormatException('Invalid update metadata');
    }
    final apkUri = _httpsUri(json['apkUrl'], 'APK URL');
    final apkSizeValue = json['apkSize'];
    final apkSize = apkSizeValue == null ? null : apkSizeValue is int ? apkSizeValue : -1;
    if (apkSize != null && (apkSize <= 0 || apkSize > 512 * 1024 * 1024)) {
      throw const FormatException('Invalid APK size');
    }

    final deltaKeys = ['baseVersionCode', 'baseSha256', 'deltaUrl',
      'deltaSha256', 'deltaSize', 'targetSize'];
    final hasAnyDelta = deltaKeys.any(json.containsKey);
    if (!hasAnyDelta) {
      return MichaelUpdateMetadata._(
        versionCode: code, versionName: name, sha256: (hash as String).toLowerCase(),
        apkUri: apkUri, apkSize: apkSize,
      );
    }
    if (!deltaKeys.every(json.containsKey)) {
      throw const FormatException('Incomplete differential metadata');
    }
    final baseCode = json['baseVersionCode'];
    final baseHash = json['baseSha256'];
    final deltaHash = json['deltaSha256'];
    final deltaSizeValue = json['deltaSize'];
    final targetSizeValue = json['targetSize'];
    final deltaSize = deltaSizeValue is int ? deltaSizeValue : -1;
    final targetSize = targetSizeValue is int ? targetSizeValue : -1;
    final deltaUri = _httpsUri(json['deltaUrl'], 'Delta URL');
    if (baseCode is! int || baseCode < 1 || baseCode >= code ||
        !_validHash(baseHash) || !_validHash(deltaHash) ||
        deltaSize <= 0 || targetSize <= 0 ||
        targetSize > 512 * 1024 * 1024 ||
        (apkSize != null && targetSize != apkSize) ||
        deltaSize >= (apkSize ?? targetSize)) {
      throw const FormatException('Invalid differential metadata');
    }
    return MichaelUpdateMetadata._(
      versionCode: code, versionName: name, sha256: (hash as String).toLowerCase(),
      apkUri: apkUri, apkSize: apkSize, baseVersionCode: baseCode,
      baseSha256: (baseHash as String).toLowerCase(), deltaUri: deltaUri,
      deltaSha256: (deltaHash as String).toLowerCase(),
      deltaSize: deltaSize, targetSize: targetSize,
    );
  }

  bool get hasDelta => deltaUri != null;
  bool isNewerThan(int installedVersionCode) => versionCode > installedVersionCode;
  bool matchesDigest(String digest) => sha256 == digest.toLowerCase();
}
