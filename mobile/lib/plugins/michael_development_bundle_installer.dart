import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'michael_native_module_host.dart';
import 'michael_plugin_zip_guard.dart';

class MichaelDevelopmentModule {
  const MichaelDevelopmentModule({
    required this.id,
    required this.version,
    required this.entrypoint,
    required this.dexPath,
    required this.sha256,
  });

  final String id;
  final String version;
  final String entrypoint;
  final String dexPath;
  final String sha256;
}

class MichaelDevelopmentBundle {
  const MichaelDevelopmentBundle({
    required this.id,
    required this.version,
    required this.publisherId,
    required this.publisherKeyId,
    required this.minHostApi,
    required this.modules,
  });

  final String id;
  final String version;
  final String publisherId;
  final String publisherKeyId;
  final String minHostApi;
  final List<MichaelDevelopmentModule> modules;
}

/// Offline .mdev verifier and transactional native-module installer.
///
/// A module is executable code with the app's process privileges. The caller
/// must show the publisher fingerprint and obtain explicit user confirmation
/// before calling install. This installer never downloads code.
class MichaelDevelopmentBundleInstaller {
  MichaelDevelopmentBundleInstaller({
    MichaelNativeModuleHost? host,
    this.hostApiVersion = '1.3.0',
  }) : _host = host ?? MichaelNativeModuleHost();

  static const int _maxPackageBytes = 64 * 1024 * 1024;
  static const int _maxExpandedBytes = 96 * 1024 * 1024;
  static const int _maxFiles = 128;
  static const int _maxDexBytes = 32 * 1024 * 1024;
  static const String _activePrefix = 'michael.native.module.active.';
  final MichaelNativeModuleHost _host;
  final String hostApiVersion;
  bool _initialized = false;

  MichaelDevelopmentBundle inspect(
    Uint8List packageBytes, {
    required String publicKey,
  }) {
    if (packageBytes.isEmpty || packageBytes.length > _maxPackageBytes) {
      throw const FormatException('حجم بسته توسعه خارج از محدوده مجاز است.');
    }
    validateMichaelPluginZip(
      packageBytes,
      maxFiles: _maxFiles,
      maxSingleFileBytes: _maxDexBytes,
      maxExpandedBytes: _maxExpandedBytes,
    );
    final archive = ZipDecoder().decodeBytes(packageBytes, verify: true);
    if (archive.files.length > _maxFiles) {
      throw const FormatException('تعداد فایل‌های بسته توسعه بیش از حد مجاز است.');
    }

    final files = <String, Uint8List>{};
    var expanded = 0;
    for (final entry in archive.files) {
      final path = _safePath(entry.name);
      if (entry.isSymbolicLink) {
        throw FormatException('لینک نمادین در بسته توسعه مجاز نیست: $path');
      }
      if (!entry.isFile) continue;
      if (entry.size > _maxDexBytes) {
        throw FormatException('فایل بسته بیش از حد بزرگ است: $path');
      }
      if (files.containsKey(path)) {
        throw FormatException('مسیر تکراری در بسته توسعه: $path');
      }
      expanded += entry.size;
      if (expanded > _maxExpandedBytes) {
        throw const FormatException('حجم استخراج‌شده بسته توسعه بیش از حد مجاز است.');
      }
      files[path] = Uint8List.fromList(entry.content);
    }

    final manifestBytes = files['manifest.json'];
    final checksumsBytes = files['checksums.json'];
    final signatureBytes = files['signature.ed25519'];
    if (manifestBytes == null || checksumsBytes == null || signatureBytes == null) {
      throw const FormatException('بسته توسعه به manifest، checksums و امضای Ed25519 نیاز دارد.');
    }
    if (signatureBytes.length != 64) {
      throw const FormatException('طول امضای Ed25519 معتبر نیست.');
    }

    final decoded = jsonDecode(utf8.decode(manifestBytes));
    if (decoded is! Map<String, dynamic> || decoded['schemaVersion'] != 1) {
      throw const FormatException('نسخه یا ساختار manifest بسته توسعه پشتیبانی نمی‌شود.');
    }
    final bundleId = _requiredString(decoded, 'bundleId');
    final version = _requiredString(decoded, 'version');
    final publisherId = _requiredString(decoded, 'publisherId');
    final publisherKeyId = _requiredString(decoded, 'publisherKeyId');
    final minHostApi = _requiredString(decoded, 'minHostApi');
    if (!_validId.hasMatch(bundleId) ||
        !_validId.hasMatch(publisherId) ||
        publisherKeyId.length > 128 ||
        !_semver.hasMatch(version) ||
        !_semver.hasMatch(minHostApi)) {
      throw const FormatException('شناسه یا نسخه بسته توسعه معتبر نیست.');
    }
    if (_compareVersions(hostApiVersion, minHostApi) < 0) {
      throw FormatException(
        'این بسته به Host API $minHostApi نیاز دارد؛ نسخه فعلی $hostApiVersion است.',
      );
    }

    final rawModules = decoded['nativeModules'];
    if (rawModules is! List || rawModules.isEmpty || rawModules.length > 16) {
      throw const FormatException('بسته توسعه باید بین ۱ تا ۱۶ ماژول بومی داشته باشد.');
    }
    final modules = <MichaelDevelopmentModule>[];
    final ids = <String>{};
    for (final raw in rawModules) {
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('تعریف ماژول بومی معتبر نیست.');
      }
      final id = _requiredString(raw, 'id');
      final moduleVersion = _requiredString(raw, 'version');
      final entrypoint = _requiredString(raw, 'entrypoint');
      final dexPath = _safePath(_requiredString(raw, 'dexPath'));
      final hash = _requiredString(raw, 'sha256').toLowerCase();
      if (!_validId.hasMatch(id) ||
          !_semver.hasMatch(moduleVersion) ||
          !RegExp(r'^[A-Za-z_$][A-Za-z0-9_$.]*$').hasMatch(entrypoint) ||
          !dexPath.startsWith('modules/') ||
          !dexPath.toLowerCase().endsWith('.dex') ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
          !ids.add(id)) {
        throw const FormatException('شناسه، مسیر یا نسخه ماژول بومی معتبر نیست.');
      }
      final dexBytes = files[dexPath];
      if (dexBytes == null || dexBytes.isEmpty || dexBytes.length > _maxDexBytes) {
        throw FormatException('فایل DEX ماژول پیدا نشد یا اندازه آن نامعتبر است: $dexPath');
      }
      final actual = sha256.convert(dexBytes).toString();
      if (actual != hash) {
        throw FormatException('SHA-256 فایل DEX با manifest یکسان نیست: $dexPath');
      }
      modules.add(MichaelDevelopmentModule(
        id: id,
        version: moduleVersion,
        entrypoint: entrypoint,
        dexPath: dexPath,
        sha256: hash,
      ));
    }

    final checksums = jsonDecode(utf8.decode(checksumsBytes));
    if (checksums is! Map<String, dynamic>) {
      throw const FormatException('checksums.json باید یک شیء JSON باشد.');
    }
    final expected = files.keys
        .where((path) => path != 'checksums.json' && path != 'signature.ed25519')
        .toSet();
    if (checksums.keys.toSet().difference(expected).isNotEmpty ||
        expected.difference(checksums.keys.toSet()).isNotEmpty) {
      throw const FormatException('فهرست checksum باید دقیقاً تمام فایل‌های بسته را پوشش دهد.');
    }
    for (final path in expected) {
      final hash = checksums[path];
      if (hash is! String || !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(hash) ||
          sha256.convert(files[path]!).toString() != hash.toLowerCase()) {
        throw FormatException('فایل بسته توسعه تغییر کرده یا checksum نامعتبر است: $path');
      }
    }

    final keyBytes = _decodePublicKey(publicKey);
    final signedPayload = Uint8List.fromList([
      ...manifestBytes,
      10,
      ...checksumsBytes,
    ]);
    // Ed25519 verification is repeated at install time by calling inspect.
    _pendingVerification = _PendingVerification(
      payload: signedPayload,
      signature: signatureBytes,
      key: keyBytes,
    );
    return MichaelDevelopmentBundle(
      id: bundleId,
      version: version,
      publisherId: publisherId,
      publisherKeyId: publisherKeyId,
      minHostApi: minHostApi,
      modules: List.unmodifiable(modules),
    );
  }

  _PendingVerification? _pendingVerification;

  Future<MichaelDevelopmentBundle> install(
    Uint8List packageBytes, {
    required String publicKey,
  }) async {
    final bundle = inspect(packageBytes, publicKey: publicKey);
    final pending = _pendingVerification!;
    final algorithm = Ed25519();
    final valid = await algorithm.verify(
      pending.payload,
      signature: Signature(
        pending.signature,
        publicKey: SimplePublicKey(pending.key, type: KeyPairType.ed25519),
      ),
    );
    _pendingVerification = null;
    if (!valid) {
      throw const FormatException('امضای ناشر بسته توسعه معتبر نیست.');
    }

    final archive = ZipDecoder().decodeBytes(packageBytes, verify: true);
    final payloads = <String, Uint8List>{
      for (final entry in archive.files)
        if (entry.isFile && entry.name != 'manifest.json' &&
            entry.name != 'checksums.json' && entry.name != 'signature.ed25519')
          _safePath(entry.name): Uint8List.fromList(entry.content),
    };
    final support = await getApplicationSupportDirectory();
    final root = Directory('${support.path}/michael_native_modules');
    await root.create(recursive: true);
    final preferences = await SharedPreferences.getInstance();
    final snapshots = <String, String?>{};
    final newPaths = <String, String>{};
    final activated = <String>[];

    try {
      for (final module in bundle.modules) {
        final key = '$_activePrefix${module.id}';
        snapshots[module.id] = preferences.getString(key);
        final destination = Directory(
          '${root.path}/${module.id}/${module.version}',
        );
        if (await destination.exists()) {
          throw StateError('این نسخه از ماژول قبلاً نصب شده است: ${module.id}');
        }
        final staging = Directory(
          '${root.path}/.staging-${module.id}-${DateTime.now().microsecondsSinceEpoch}',
        );
        await staging.create(recursive: true);
        final output = File('${staging.path}/module.dex');
        await output.writeAsBytes(payloads[module.dexPath]!, flush: true);
        await destination.parent.create(recursive: true);
        await staging.rename(destination.path);
        newPaths[module.id] = '${destination.path}/module.dex';
      }

      // Stop old modules only after every new payload has been staged.
      for (final module in bundle.modules) {
        await _host.unload(module.id);
      }
      for (final module in bundle.modules) {
        final path = newPaths[module.id]!;
        await _host.load(
          moduleId: module.id,
          version: module.version,
          entrypoint: module.entrypoint,
          dexFile: File(path),
        );
        activated.add(module.id);
      }
      for (final module in bundle.modules) {
        final key = '$_activePrefix${module.id}';
        final metadata = <String, Object?>{
          'version': module.version,
          'entrypoint': module.entrypoint,
          'path': newPaths[module.id],
          'sha256': module.sha256,
          'publisherId': bundle.publisherId,
          'publisherKeyId': bundle.publisherKeyId,
        };
        final saved = await preferences.setString(key, jsonEncode(metadata));
        if (!saved) throw StateError('ذخیره وضعیت فعال ماژول ناموفق بود.');
      }
      _initialized = true;
      return bundle;
    } catch (_) {
      for (final id in activated.reversed) {
        try { await _host.unload(id); } catch (_) {}
      }
      for (final module in bundle.modules) {
        final previous = snapshots[module.id];
        if (previous != null) {
          try {
            final metadata = jsonDecode(previous) as Map<String, dynamic>;
            final oldFile = File(metadata['path'] as String);
            if (await oldFile.exists()) {
              await _host.load(
                moduleId: module.id,
                version: metadata['version'] as String,
                entrypoint: metadata['entrypoint'] as String,
                dexFile: oldFile,
              );
            }
          } catch (_) {
            // The previous package remains on disk for manual recovery.
          }
          await preferences.setString('$_activePrefix${module.id}', previous);
        } else {
          await preferences.remove('$_activePrefix${module.id}');
        }
      }
      for (final path in newPaths.values) {
        final directory = Directory(File(path).parent.path);
        if (await directory.exists()) {
          try { await directory.delete(recursive: true); } catch (_) {}
        }
      }
      rethrow;
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    if (!Platform.isAndroid) return;
    final preferences = await SharedPreferences.getInstance();
    final support = await getApplicationSupportDirectory();
    final rootDirectory = Directory('${support.path}/michael_native_modules');
    if (!await rootDirectory.exists()) return;
    final root = await rootDirectory.resolveSymbolicLinks();
    for (final key in preferences.getKeys().where((k) => k.startsWith(_activePrefix))) {
      try {
        final metadata = jsonDecode(preferences.getString(key)!) as Map<String, dynamic>;
        final path = File(metadata['path'] as String);
        final canonical = await path.resolveSymbolicLinks();
        if (!canonical.startsWith('$root${Platform.pathSeparator}')) continue;
        final bytes = await File(canonical).readAsBytes();
        if (sha256.convert(bytes).toString() != metadata['sha256']) continue;
        final id = key.substring(_activePrefix.length);
        await _host.load(
          moduleId: id,
          version: metadata['version'] as String,
          entrypoint: metadata['entrypoint'] as String,
          dexFile: File(canonical),
        );
      } catch (_) {
        // Keep invalid modules on disk but do not load them at startup.
      }
    }
  }

  static final RegExp _validId = RegExp(r'^[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+){1,}
  static final RegExp _semver = RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$');

  String _requiredString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String || value.trim().isEmpty || value.length > 256) {
      throw FormatException('فیلد $key در manifest معتبر نیست.');
    }
    return value.trim();
  }

  String _safePath(String input) {
    final path = input.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
    if (path.isEmpty || path.startsWith('/') || path.contains(':') ||
        path.split('/').any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw FormatException('مسیر ناامن در بسته توسعه: $input');
    }
    return path;
  }

  Uint8List _decodePublicKey(String value) {
    final normalized = value.trim().replaceAll(RegExp(r'\s+'), '');
    final bytes = RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(normalized)
        ? Uint8List.fromList(List.generate(32, (i) =>
            int.parse(normalized.substring(i * 2, i * 2 + 2), radix: 16)))
        : Uint8List.fromList(base64.decode(normalized));
    if (bytes.length != 32) {
      throw const FormatException('کلید عمومی Ed25519 باید ۳۲ بایت باشد.');
    }
    return bytes;
  }

  int _compareVersions(String a, String b) {
    final aa = a.split(RegExp(r'[-+]')).first.split('.').map((x) => int.parse(x)).toList();
    final bb = b.split(RegExp(r'[-+]')).first.split('.').map((x) => int.parse(x)).toList();
    for (var i = 0; i < 3; i++) {
      if (aa[i] != bb[i]) return aa[i].compareTo(bb[i]);
    }
    return 0;
  }
}

class _PendingVerification {
  const _PendingVerification({
    required this.payload,
    required this.signature,
    required this.key,
  });
  final Uint8List payload;
  final Uint8List signature;
  final Uint8List key;
}
);
  static final RegExp _semver = RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$');

  String _requiredString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String || value.trim().isEmpty || value.length > 256) {
      throw FormatException('فیلد $key در manifest معتبر نیست.');
    }
    return value.trim();
  }

  String _safePath(String input) {
    final path = input.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
    if (path.isEmpty || path.startsWith('/') || path.contains(':') ||
        path.split('/').any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw FormatException('مسیر ناامن در بسته توسعه: $input');
    }
    return path;
  }

  Uint8List _decodePublicKey(String value) {
    final normalized = value.trim().replaceAll(RegExp(r'\s+'), '');
    final bytes = RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(normalized)
        ? Uint8List.fromList(List.generate(32, (i) =>
            int.parse(normalized.substring(i * 2, i * 2 + 2), radix: 16)))
        : Uint8List.fromList(base64.decode(normalized));
    if (bytes.length != 32) {
      throw const FormatException('کلید عمومی Ed25519 باید ۳۲ بایت باشد.');
    }
    return bytes;
  }

  int _compareVersions(String a, String b) {
    final aa = a.split(RegExp(r'[-+]')).first.split('.').map((x) => int.parse(x)).toList();
    final bb = b.split(RegExp(r'[-+]')).first.split('.').map((x) => int.parse(x)).toList();
    for (var i = 0; i < 3; i++) {
      if (aa[i] != bb[i]) return aa[i].compareTo(bb[i]);
    }
    return 0;
  }
}

class _PendingVerification {
  const _PendingVerification({
    required this.payload,
    required this.signature,
    required this.key,
  });
  final Uint8List payload;
  final Uint8List signature;
  final Uint8List key;
}
