import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'michael_plugin_hardware_host.dart';
import 'michael_plugin_installer.dart';
import 'michael_plugin_js_runtime.dart';
import 'michael_plugin_manifest.dart';
import 'michael_plugin_registry.dart';
import 'michael_plugin_zip_guard.dart';

class MichaelManagedPlugin {
  const MichaelManagedPlugin({
    required this.manifest,
    required this.directory,
    required this.enabled,
  });

  final MichaelPluginManifest manifest;
  final Directory directory;
  final bool enabled;
}

/// App-private plugin lifecycle. Publisher keys are pinned in secure storage;
/// plugin code receives JSON only and cannot call native APIs directly.
class MichaelPluginPlatform {
  MichaelPluginPlatform({this.hardwareHost});

  final MichaelPluginHardwareHost? hardwareHost;

  final MichaelPluginRegistry registry = MichaelPluginRegistry();
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final Map<String, MichaelManagedPlugin> _installed = {};
  final Map<String, MichaelPluginJsRuntime> _runtimes = {};
  late Directory _root;
  late MichaelPluginInstaller _installer;
  bool _initialized = false;

  bool get isInitialized => _initialized;
  List<MichaelManagedPlugin> get plugins =>
      _installed.values.toList(growable: false);

  Future<void> initialize() async {
    if (_initialized) return;
    _root = await getApplicationSupportDirectory();
    _installer = MichaelPluginInstaller(rootDirectory: _root);
    final pluginRoot = Directory('${_root.path}/plugins');
    if (await pluginRoot.exists()) {
      await for (final idDirectory in pluginRoot.list(followLinks: false)) {
        if (idDirectory is! Directory ||
            idDirectory.path.split(Platform.pathSeparator).last.startsWith('.')) {
          continue;
        }
        final versions = <Directory>[];
        await for (final versionDirectory in idDirectory.list(followLinks: false)) {
          if (versionDirectory is Directory) versions.add(versionDirectory);
        }
        // Load exactly one version per plugin ID. Directory iteration order is
        // filesystem-dependent; prefer the newest semantic version and fall
        // back only when that version fails integrity or compatibility checks.
        versions.sort((a, b) => _compareVersionNames(
          b.path.split(Platform.pathSeparator).last,
          a.path.split(Platform.pathSeparator).last,
        ));
        for (final versionDirectory in versions) {
          try {
            await _loadInstalledDirectory(versionDirectory);
            break;
          } catch (_) {
            // Keep invalid versions for recovery, but never register or execute.
          }
        }
      }
    }
    _initialized = true;
  }

  MichaelPluginManifest inspectPackage(Uint8List packageBytes) {
    if (packageBytes.isEmpty || packageBytes.length > 32 * 1024 * 1024) {
      throw const FormatException('حجم بسته افزونه خارج از محدوده مجاز است.');
    }
    validateMichaelPluginZip(
      packageBytes,
      maxFiles: 256,
      maxSingleFileBytes: 16 * 1024 * 1024,
      maxExpandedBytes: 64 * 1024 * 1024,
    );
    final archive = ZipDecoder().decodeBytes(packageBytes, verify: true);
    if (archive.files.length > 256) {
      throw const FormatException('تعداد فایل‌های بسته افزونه بیش از حد مجاز است.');
    }
    var expandedBytes = 0;
    for (final file in archive.files) {
      if (file.size > 16 * 1024 * 1024) {
        throw const FormatException('یکی از فایل‌های افزونه بیش از حد بزرگ است.');
      }
      expandedBytes += file.size;
      if (expandedBytes > 64 * 1024 * 1024) {
        throw const FormatException('حجم استخراج‌شده بسته افزونه بیش از حد مجاز است.');
      }
    }
    ArchiveFile? entry;
    for (final file in archive.files) {
      if (file.name == 'manifest.json' && file.isFile) { entry = file; break; }
    }
    if (entry == null) {
      throw const FormatException('بسته افزونه manifest.json ندارد.');
    }
    final decoded = jsonDecode(utf8.decode(entry.content));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('ساختار manifest افزونه معتبر نیست.');
    }
    return MichaelPluginManifest.fromJson(decoded);
  }

  /// Reads the publisher's Ed25519 public-key hint embedded in a package.
  /// The key still needs an independently checked fingerprint on first trust.
  String? inspectPackagePublisherPublicKey(Uint8List packageBytes) {
    validateMichaelPluginZip(
      packageBytes,
      maxFiles: 256,
      maxSingleFileBytes: 16 * 1024 * 1024,
      maxExpandedBytes: 64 * 1024 * 1024,
    );
    final archive = ZipDecoder().decodeBytes(packageBytes, verify: true);
    for (final file in archive.files) {
      if (file.name != 'publisher-public-key.json' || !file.isFile) continue;
      final decoded = jsonDecode(utf8.decode(file.content));
      if (decoded is! Map<String, dynamic> ||
          decoded['algorithm'] != 'Ed25519' ||
          decoded['publicKeyHex'] is! String) {
        throw const FormatException('ساختار کلید عمومی تعبیه‌شده معتبر نیست.');
      }
      final value = (decoded['publicKeyHex'] as String).trim();
      if (!RegExp(r'^[a-fA-F0-9]{64}
    Uint8List packageBytes, {
    required String publisherPublicKeyBase64,
  }) async {
    _ensureInitialized();
    final manifest = inspectPackage(packageBytes);
    final keyBytes = _decodePublisherKey(publisherPublicKeyBase64);
    if (keyBytes.length != 32) {
      throw const FormatException('کلید عمومی Ed25519 باید دقیقاً ۳۲ بایت باشد.');
    }
    final publicKey = SimplePublicKey(keyBytes, type: KeyPairType.ed25519);
    final algorithm = Ed25519();
    final previous = _installed[manifest.id];
    final publisherStorageKey = _publisherKeyStorageId(
      manifest.publisherId,
      manifest.publisherKeyId,
    );
    final pinnedPublisherKey = await _secureStorage.read(key: publisherStorageKey);
    if (pinnedPublisherKey != null) {
      final pinnedBytes = _decodePublisherKey(pinnedPublisherKey);
      if (pinnedBytes.length != keyBytes.length ||
          List<int>.generate(keyBytes.length, (i) => keyBytes[i] ^ pinnedBytes[i])
              .fold<int>(0, (a, b) => a | b) != 0) {
        throw const FormatException(
          'کلید ناشر با کلید قبلاً ثبت‌شده یکسان نیست؛ به‌روزرسانی رد شد.',
        );
      }
    }
    if (previous != null) {
      if (previous.manifest.publisherId != manifest.publisherId ||
          previous.manifest.publisherKeyId != manifest.publisherKeyId) {
        throw const FormatException(
          'تغییر هویت ناشر در به‌روزرسانی مجاز نیست.',
        );
      }
      if (_compareVersionNames(manifest.version, previous.manifest.version) <= 0) {
        throw const FormatException(
          'نسخه جدید باید از نسخه نصب‌شده بالاتر باشد؛ downgrade و جایگزینی هم‌نسخه ممنوع است.',
        );
      }
    }
    final installed = await _installer.install(
      packageBytes,
      verifySignature: ({required signedPayload, required signature}) async {
        try {
          return await algorithm.verify(
            signedPayload,
            signature: Signature(signature, publicKey: publicKey),
          );
        } catch (_) {
          return false;
        }
      },
    );

    final runtime = MichaelPluginJsRuntime();
    final previousRuntime = _runtimes[manifest.id];
    var registrySwitched = false;
    var previousUnregistered = false;
    try {
      await runtime.load(
        manifest: installed.manifest,
        packageDirectory: installed.directory,
      );
      if (previous != null) {
        registry.unregister(manifest.id);
        previousUnregistered = true;
      }
      registry.register(installed.manifest, enabled: true);
      registrySwitched = true;
      _runtimes[manifest.id] = runtime;
      final managed = MichaelManagedPlugin(
        manifest: installed.manifest,
        directory: installed.directory,
        enabled: true,
      );
      _installed[manifest.id] = managed;
      await _secureStorage.write(
        key: _enabledStorageId(manifest.id),
        value: 'true',
      );
      if (pinnedPublisherKey == null) {
        await _secureStorage.write(
          key: publisherStorageKey,
          value: base64.encode(keyBytes),
        );
      }
      if (previous != null) {
        // A new signed version starts with a clean hardware session and fresh
        // capability consent, because its declared use cases may have changed.
        await hardwareHost?.releasePluginResources(manifest.id);
        await hardwareHost?.revokePluginGrants(manifest.id);
      }
      if (previous != null && previous.manifest.version != manifest.version) {
        await _installer.uninstall(manifest.id, previous.manifest.version);
      }
      // Dispose the previous interpreter only after all rollback-sensitive
      // filesystem and secure-storage operations have succeeded.
      await previousRuntime?.dispose();
      return managed;
    } catch (_) {
      await runtime.dispose();
      if (registrySwitched) registry.unregister(manifest.id);
      if (previous != null) {
        if (previousUnregistered || registrySwitched) {
          registry.register(previous.manifest, enabled: previous.enabled);
        }
        _installed[manifest.id] = previous;
        if (previousRuntime == null) {
          _runtimes.remove(manifest.id);
        } else {
          _runtimes[manifest.id] = previousRuntime;
        }
      } else {
        _installed.remove(manifest.id);
        _runtimes.remove(manifest.id);
      }
      await _installer.uninstall(manifest.id, manifest.version);
      rethrow;
    }
  }

  Future<void> _loadInstalledDirectory(Directory directory) async {
    final manifestFile = File('${directory.path}/manifest.json');
    final checksumsFile = File('${directory.path}/checksums.json');
    final signatureFile = File('${directory.path}/signature.ed25519');
    if (!await manifestFile.exists() ||
        !await checksumsFile.exists() ||
        !await signatureFile.exists()) {
      throw const FormatException('Installed plugin signature files are missing.');
    }
    final manifestBytes = await manifestFile.readAsBytes();
    final checksumsBytes = await checksumsFile.readAsBytes();
    final signatureBytes = await signatureFile.readAsBytes();
    final manifest = MichaelPluginManifest.decode(utf8.decode(manifestBytes));
    final encodedKey = await _secureStorage.read(
      key: _publisherKeyStorageId(manifest.publisherId, manifest.publisherKeyId),
    );
    if (encodedKey == null) {
      throw const FormatException('Publisher key is not trusted on this device.');
    }
    final key = SimplePublicKey(
      base64.decode(encodedKey),
      type: KeyPairType.ed25519,
    );
    final valid = await Ed25519().verify(
      [...manifestBytes, 10, ...checksumsBytes],
      signature: Signature(signatureBytes, publicKey: key),
    );
    if (!valid) throw const FormatException('Installed plugin signature is invalid.');
    final checksums = jsonDecode(utf8.decode(checksumsBytes));
    if (checksums is! Map<String, dynamic>) {
      throw const FormatException('Installed plugin checksums are malformed.');
    }
    for (final item in checksums.entries) {
      final relative = item.key;
      if (relative is! String || relative.startsWith('/') ||
          relative.split('/').any((part) => part.isEmpty || part == '.' || part == '..') ||
          item.value is! String) {
        throw const FormatException('Installed plugin contains an unsafe checksum path.');
      }
      final file = File('${directory.path}/$relative');
      if (!await file.exists()) throw FormatException('Installed plugin file is missing: $relative');
      final actual = sha256.convert(await file.readAsBytes()).toString();
      if (actual != (item.value as String).toLowerCase()) {
        throw FormatException('Installed plugin file integrity check failed: $relative');
      }
    }

    final enabled = await _secureStorage.read(key: _enabledStorageId(manifest.id)) != 'false';
    MichaelPluginJsRuntime? runtime;
    if (enabled) {
      runtime = MichaelPluginJsRuntime();
      try {
        // Validate and load code before publishing the plugin to the registry.
        // A broken newest version must not leave a ghost registration that
        // prevents the previous valid version from being considered.
        await runtime.load(manifest: manifest, packageDirectory: directory);
      } catch (_) {
        await runtime.dispose();
        rethrow;
      }
    }
    try {
      registry.register(manifest, enabled: enabled);
    } catch (_) {
      await runtime?.dispose();
      rethrow;
    }
    if (runtime != null) _runtimes[manifest.id] = runtime;
    _installed[manifest.id] = MichaelManagedPlugin(
      manifest: manifest,
      directory: directory,
      enabled: enabled,
    );
  }

  Future<String> executeCommand({
    required String pluginId,
    required String commandId,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    final runtime = _runtimes[pluginId];
    if (plugin == null || !plugin.enabled || runtime == null) {
      return 'این افزونه نصب یا فعال نیست.';
    }
    try {
      final result = runtime.invokeCommand(commandId, const {
        'source': 'michael.voice',
        'locale': 'fa-IR',
      });
      var finalResult = result;
      final rawRequests = result?['hardwareRequests'];
      if (rawRequests != null) {
        if (rawRequests is! List) {
          return 'افزونه ${plugin.manifest.name} درخواست سخت‌افزاری نامعتبر فرستاد؛ مکالمه مایکل ادامه دارد.';
        }
        final host = hardwareHost;
        if (host == null) {
          return 'پل سخت‌افزاری میزبان پیکربندی نشده است؛ فرمان افزونه اجرا نشد.';
        }
        final hardwareResults = await host.executeRequests(
          manifest: plugin.manifest,
          requests: rawRequests,
        );
        finalResult = runtime.invokeHardwareResult(hardwareResults) ?? result;
      }
      final message = finalResult?['message'] ?? result?['message'];
      if (message is String && message.trim().isNotEmpty) {
        final safeMessage = message.trim();
        return safeMessage.length > 4000
            ? safeMessage.substring(0, 4000)
            : safeMessage;
      }
      if (rawRequests is List) {
        final successful = rawRequests.isNotEmpty;
        return successful
            ? 'درخواست سخت‌افزاری افزونه پردازش شد.'
            : 'افزونه ${plugin.manifest.name} فرمان را دریافت کرد.';
      }
      return 'افزونه ${plugin.manifest.name} فرمان را دریافت کرد، اما پاسخ متنی معتبری نداد.';
    } catch (error) {
      // A plugin exception must never escape into or interrupt the main chat.
      return 'اجرای افزونه ${plugin.manifest.name} ناموفق بود؛ مکالمه مایکل ادامه دارد. جزئیات: ${error.runtimeType}';
    }
  }

  Future<void> setEnabled(String pluginId, bool enabled) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null) throw StateError('افزونه نصب نشده است.');
    final storageKey = _enabledStorageId(pluginId);
    final previousStored = await _secureStorage.read(key: storageKey);
    final previousRuntime = _runtimes[pluginId];
    MichaelPluginJsRuntime? candidate;
    try {
      if (enabled && previousRuntime == null) {
        candidate = MichaelPluginJsRuntime();
        await candidate.load(
          manifest: plugin.manifest,
          packageDirectory: plugin.directory,
        );
      }

      // Persist first. If storage fails, the in-memory registry/runtime remain
      // unchanged and the caller can safely retry.
      await _secureStorage.write(
        key: storageKey,
        value: enabled ? 'true' : 'false',
      );
      registry.setEnabled(pluginId, enabled);

      if (enabled) {
        if (candidate != null) _runtimes[pluginId] = candidate;
      } else {
        // Release every resource acquired by this plugin before unloading JS.
        try {
          await hardwareHost?.releasePluginResources(pluginId);
          await hardwareHost?.revokePluginGrants(pluginId);
        } catch (_) {
          // Resource release is best-effort; the platform watchdog remains active.
        }
        _runtimes.remove(pluginId);
        await previousRuntime?.dispose();
      }

      _installed[pluginId] = MichaelManagedPlugin(
        manifest: plugin.manifest,
        directory: plugin.directory,
        enabled: enabled,
      );
    } catch (_) {
      await candidate?.dispose();
      // Restore persisted state if the registry/runtime transition failed.
      if (previousStored == null) {
        await _secureStorage.delete(key: storageKey);
      } else {
        await _secureStorage.write(key: storageKey, value: previousStored);
      }
      registry.setEnabled(pluginId, plugin.enabled);
      if (previousRuntime != null) _runtimes[pluginId] = previousRuntime;
      rethrow;
    }
  }

  Future<void> uninstall(String pluginId) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null) return;
    // Stop hardware resources before unloading code and removing files.
    // Consent and publisher trust are revoked only when no remaining installed
    // plugin references the same publisher key.
    try {
      await hardwareHost?.releasePluginResources(pluginId);
      await hardwareHost?.revokePluginGrants(pluginId);
    } catch (_) {
      // Continue cleanup; individual host drivers must also observe app lifecycle.
    }
    await _runtimes.remove(pluginId)?.dispose();
    registry.unregister(pluginId);
    await _installer.uninstall(pluginId, plugin.manifest.version);
    _installed.remove(pluginId);
    await _secureStorage.delete(key: _enabledStorageId(pluginId));
    final stillUsesPublisherKey = _installed.values.any((other) =>
      other.manifest.publisherId == plugin.manifest.publisherId &&
      other.manifest.publisherKeyId == plugin.manifest.publisherKeyId);
    if (!stillUsesPublisherKey) {
      await _secureStorage.delete(
        key: _publisherKeyStorageId(
          plugin.manifest.publisherId,
          plugin.manifest.publisherKeyId,
        ),
      );
    }
  }

  Uint8List _decodePublisherKey(String encoded) {
    final value = encoded.trim().replaceAll(RegExp(r'\s+'), '');
    if (RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(value)) {
      return Uint8List.fromList(List.generate(
        32,
        (index) => int.parse(value.substring(index * 2, index * 2 + 2), radix: 16),
      ));
    }
    try {
      return Uint8List.fromList(base64.decode(value));
    } on FormatException {
      throw const FormatException('کلید عمومی باید Base64 معتبر یا ۶۴ رقم هگزادسیمال باشد.');
    }
  }

  int _compareVersionNames(String left, String right) {
    final pattern = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+([0-9A-Za-z.-]+))?$');
    final a = pattern.firstMatch(left);
    final b = pattern.firstMatch(right);
    if (a == null || b == null) return left.compareTo(right);
    for (var i = 1; i <= 3; i++) {
      final comparison = int.parse(a.group(i)!).compareTo(int.parse(b.group(i)!));
      if (comparison != 0) return comparison;
    }
    final aPre = a.group(4);
    final bPre = b.group(4);
    if (aPre == null && bPre == null) return 0;
    if (aPre == null) return 1;
    if (bPre == null) return -1;
    return aPre.compareTo(bPre);
  }

  String _enabledStorageId(String pluginId) => 'michael.plugin.enabled.$pluginId';

  String _publisherKeyStorageId(String publisherId, String keyId) =>
      'michael.plugin.publisher.$publisherId.$keyId';

  void _ensureInitialized() {
    if (!_initialized) throw StateError('مدیر افزونه هنوز آماده نشده است.');
  }

  Future<void> dispose() async {
    for (final runtime in _runtimes.values) {
      await runtime.dispose();
    }
    _runtimes.clear();
  }
}
).hasMatch(value)) {
        throw const FormatException('کلید عمومی تعبیه‌شده باید ۳۲ بایت Ed25519 باشد.');
      }
      return value;
    }
    return null;
  }

  Future<MichaelManagedPlugin> installPackage(
    Uint8List packageBytes, {
    required String publisherPublicKeyBase64,
  }) async {
    _ensureInitialized();
    final manifest = inspectPackage(packageBytes);
    final keyBytes = _decodePublisherKey(publisherPublicKeyBase64);
    if (keyBytes.length != 32) {
      throw const FormatException('کلید عمومی Ed25519 باید دقیقاً ۳۲ بایت باشد.');
    }
    final publicKey = SimplePublicKey(keyBytes, type: KeyPairType.ed25519);
    final algorithm = Ed25519();
    final previous = _installed[manifest.id];
    final publisherStorageKey = _publisherKeyStorageId(
      manifest.publisherId,
      manifest.publisherKeyId,
    );
    final pinnedPublisherKey = await _secureStorage.read(key: publisherStorageKey);
    if (pinnedPublisherKey != null) {
      final pinnedBytes = _decodePublisherKey(pinnedPublisherKey);
      if (pinnedBytes.length != keyBytes.length ||
          List<int>.generate(keyBytes.length, (i) => keyBytes[i] ^ pinnedBytes[i])
              .fold<int>(0, (a, b) => a | b) != 0) {
        throw const FormatException(
          'کلید ناشر با کلید قبلاً ثبت‌شده یکسان نیست؛ به‌روزرسانی رد شد.',
        );
      }
    }
    if (previous != null) {
      if (previous.manifest.publisherId != manifest.publisherId ||
          previous.manifest.publisherKeyId != manifest.publisherKeyId) {
        throw const FormatException(
          'تغییر هویت ناشر در به‌روزرسانی مجاز نیست.',
        );
      }
      if (_compareVersionNames(manifest.version, previous.manifest.version) <= 0) {
        throw const FormatException(
          'نسخه جدید باید از نسخه نصب‌شده بالاتر باشد؛ downgrade و جایگزینی هم‌نسخه ممنوع است.',
        );
      }
    }
    final installed = await _installer.install(
      packageBytes,
      verifySignature: ({required signedPayload, required signature}) async {
        try {
          return await algorithm.verify(
            signedPayload,
            signature: Signature(signature, publicKey: publicKey),
          );
        } catch (_) {
          return false;
        }
      },
    );

    final runtime = MichaelPluginJsRuntime();
    final previousRuntime = _runtimes[manifest.id];
    var registrySwitched = false;
    var previousUnregistered = false;
    try {
      await runtime.load(
        manifest: installed.manifest,
        packageDirectory: installed.directory,
      );
      if (previous != null) {
        registry.unregister(manifest.id);
        previousUnregistered = true;
      }
      registry.register(installed.manifest, enabled: true);
      registrySwitched = true;
      _runtimes[manifest.id] = runtime;
      final managed = MichaelManagedPlugin(
        manifest: installed.manifest,
        directory: installed.directory,
        enabled: true,
      );
      _installed[manifest.id] = managed;
      await _secureStorage.write(
        key: _enabledStorageId(manifest.id),
        value: 'true',
      );
      if (pinnedPublisherKey == null) {
        await _secureStorage.write(
          key: publisherStorageKey,
          value: base64.encode(keyBytes),
        );
      }
      if (previous != null) {
        // A new signed version starts with a clean hardware session and fresh
        // capability consent, because its declared use cases may have changed.
        await hardwareHost?.releasePluginResources(manifest.id);
        await hardwareHost?.revokePluginGrants(manifest.id);
      }
      if (previous != null && previous.manifest.version != manifest.version) {
        await _installer.uninstall(manifest.id, previous.manifest.version);
      }
      // Dispose the previous interpreter only after all rollback-sensitive
      // filesystem and secure-storage operations have succeeded.
      await previousRuntime?.dispose();
      return managed;
    } catch (_) {
      await runtime.dispose();
      if (registrySwitched) registry.unregister(manifest.id);
      if (previous != null) {
        if (previousUnregistered || registrySwitched) {
          registry.register(previous.manifest, enabled: previous.enabled);
        }
        _installed[manifest.id] = previous;
        if (previousRuntime == null) {
          _runtimes.remove(manifest.id);
        } else {
          _runtimes[manifest.id] = previousRuntime;
        }
      } else {
        _installed.remove(manifest.id);
        _runtimes.remove(manifest.id);
      }
      await _installer.uninstall(manifest.id, manifest.version);
      rethrow;
    }
  }

  Future<void> _loadInstalledDirectory(Directory directory) async {
    final manifestFile = File('${directory.path}/manifest.json');
    final checksumsFile = File('${directory.path}/checksums.json');
    final signatureFile = File('${directory.path}/signature.ed25519');
    if (!await manifestFile.exists() ||
        !await checksumsFile.exists() ||
        !await signatureFile.exists()) {
      throw const FormatException('Installed plugin signature files are missing.');
    }
    final manifestBytes = await manifestFile.readAsBytes();
    final checksumsBytes = await checksumsFile.readAsBytes();
    final signatureBytes = await signatureFile.readAsBytes();
    final manifest = MichaelPluginManifest.decode(utf8.decode(manifestBytes));
    final encodedKey = await _secureStorage.read(
      key: _publisherKeyStorageId(manifest.publisherId, manifest.publisherKeyId),
    );
    if (encodedKey == null) {
      throw const FormatException('Publisher key is not trusted on this device.');
    }
    final key = SimplePublicKey(
      base64.decode(encodedKey),
      type: KeyPairType.ed25519,
    );
    final valid = await Ed25519().verify(
      [...manifestBytes, 10, ...checksumsBytes],
      signature: Signature(signatureBytes, publicKey: key),
    );
    if (!valid) throw const FormatException('Installed plugin signature is invalid.');
    final checksums = jsonDecode(utf8.decode(checksumsBytes));
    if (checksums is! Map<String, dynamic>) {
      throw const FormatException('Installed plugin checksums are malformed.');
    }
    for (final item in checksums.entries) {
      final relative = item.key;
      if (relative is! String || relative.startsWith('/') ||
          relative.split('/').any((part) => part.isEmpty || part == '.' || part == '..') ||
          item.value is! String) {
        throw const FormatException('Installed plugin contains an unsafe checksum path.');
      }
      final file = File('${directory.path}/$relative');
      if (!await file.exists()) throw FormatException('Installed plugin file is missing: $relative');
      final actual = sha256.convert(await file.readAsBytes()).toString();
      if (actual != (item.value as String).toLowerCase()) {
        throw FormatException('Installed plugin file integrity check failed: $relative');
      }
    }

    final enabled = await _secureStorage.read(key: _enabledStorageId(manifest.id)) != 'false';
    MichaelPluginJsRuntime? runtime;
    if (enabled) {
      runtime = MichaelPluginJsRuntime();
      try {
        // Validate and load code before publishing the plugin to the registry.
        // A broken newest version must not leave a ghost registration that
        // prevents the previous valid version from being considered.
        await runtime.load(manifest: manifest, packageDirectory: directory);
      } catch (_) {
        await runtime.dispose();
        rethrow;
      }
    }
    try {
      registry.register(manifest, enabled: enabled);
    } catch (_) {
      await runtime?.dispose();
      rethrow;
    }
    if (runtime != null) _runtimes[manifest.id] = runtime;
    _installed[manifest.id] = MichaelManagedPlugin(
      manifest: manifest,
      directory: directory,
      enabled: enabled,
    );
  }

  Future<String> executeCommand({
    required String pluginId,
    required String commandId,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    final runtime = _runtimes[pluginId];
    if (plugin == null || !plugin.enabled || runtime == null) {
      return 'این افزونه نصب یا فعال نیست.';
    }
    try {
      final result = runtime.invokeCommand(commandId, const {
        'source': 'michael.voice',
        'locale': 'fa-IR',
      });
      var finalResult = result;
      final rawRequests = result?['hardwareRequests'];
      if (rawRequests != null) {
        if (rawRequests is! List) {
          return 'افزونه ${plugin.manifest.name} درخواست سخت‌افزاری نامعتبر فرستاد؛ مکالمه مایکل ادامه دارد.';
        }
        final host = hardwareHost;
        if (host == null) {
          return 'پل سخت‌افزاری میزبان پیکربندی نشده است؛ فرمان افزونه اجرا نشد.';
        }
        final hardwareResults = await host.executeRequests(
          manifest: plugin.manifest,
          requests: rawRequests,
        );
        finalResult = runtime.invokeHardwareResult(hardwareResults) ?? result;
      }
      final message = finalResult?['message'] ?? result?['message'];
      if (message is String && message.trim().isNotEmpty) {
        final safeMessage = message.trim();
        return safeMessage.length > 4000
            ? safeMessage.substring(0, 4000)
            : safeMessage;
      }
      if (rawRequests is List) {
        final successful = rawRequests.isNotEmpty;
        return successful
            ? 'درخواست سخت‌افزاری افزونه پردازش شد.'
            : 'افزونه ${plugin.manifest.name} فرمان را دریافت کرد.';
      }
      return 'افزونه ${plugin.manifest.name} فرمان را دریافت کرد، اما پاسخ متنی معتبری نداد.';
    } catch (error) {
      // A plugin exception must never escape into or interrupt the main chat.
      return 'اجرای افزونه ${plugin.manifest.name} ناموفق بود؛ مکالمه مایکل ادامه دارد. جزئیات: ${error.runtimeType}';
    }
  }

  Future<void> setEnabled(String pluginId, bool enabled) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null) throw StateError('افزونه نصب نشده است.');
    final storageKey = _enabledStorageId(pluginId);
    final previousStored = await _secureStorage.read(key: storageKey);
    final previousRuntime = _runtimes[pluginId];
    MichaelPluginJsRuntime? candidate;
    try {
      if (enabled && previousRuntime == null) {
        candidate = MichaelPluginJsRuntime();
        await candidate.load(
          manifest: plugin.manifest,
          packageDirectory: plugin.directory,
        );
      }

      // Persist first. If storage fails, the in-memory registry/runtime remain
      // unchanged and the caller can safely retry.
      await _secureStorage.write(
        key: storageKey,
        value: enabled ? 'true' : 'false',
      );
      registry.setEnabled(pluginId, enabled);

      if (enabled) {
        if (candidate != null) _runtimes[pluginId] = candidate;
      } else {
        // Release every resource acquired by this plugin before unloading JS.
        try {
          await hardwareHost?.releasePluginResources(pluginId);
          await hardwareHost?.revokePluginGrants(pluginId);
        } catch (_) {
          // Resource release is best-effort; the platform watchdog remains active.
        }
        _runtimes.remove(pluginId);
        await previousRuntime?.dispose();
      }

      _installed[pluginId] = MichaelManagedPlugin(
        manifest: plugin.manifest,
        directory: plugin.directory,
        enabled: enabled,
      );
    } catch (_) {
      await candidate?.dispose();
      // Restore persisted state if the registry/runtime transition failed.
      if (previousStored == null) {
        await _secureStorage.delete(key: storageKey);
      } else {
        await _secureStorage.write(key: storageKey, value: previousStored);
      }
      registry.setEnabled(pluginId, plugin.enabled);
      if (previousRuntime != null) _runtimes[pluginId] = previousRuntime;
      rethrow;
    }
  }

  Future<void> uninstall(String pluginId) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null) return;
    // Stop hardware resources before unloading code and removing files.
    // Consent and publisher trust are revoked only when no remaining installed
    // plugin references the same publisher key.
    try {
      await hardwareHost?.releasePluginResources(pluginId);
      await hardwareHost?.revokePluginGrants(pluginId);
    } catch (_) {
      // Continue cleanup; individual host drivers must also observe app lifecycle.
    }
    await _runtimes.remove(pluginId)?.dispose();
    registry.unregister(pluginId);
    await _installer.uninstall(pluginId, plugin.manifest.version);
    _installed.remove(pluginId);
    await _secureStorage.delete(key: _enabledStorageId(pluginId));
    final stillUsesPublisherKey = _installed.values.any((other) =>
      other.manifest.publisherId == plugin.manifest.publisherId &&
      other.manifest.publisherKeyId == plugin.manifest.publisherKeyId);
    if (!stillUsesPublisherKey) {
      await _secureStorage.delete(
        key: _publisherKeyStorageId(
          plugin.manifest.publisherId,
          plugin.manifest.publisherKeyId,
        ),
      );
    }
  }

  Uint8List _decodePublisherKey(String encoded) {
    final value = encoded.trim().replaceAll(RegExp(r'\s+'), '');
    if (RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(value)) {
      return Uint8List.fromList(List.generate(
        32,
        (index) => int.parse(value.substring(index * 2, index * 2 + 2), radix: 16),
      ));
    }
    try {
      return Uint8List.fromList(base64.decode(value));
    } on FormatException {
      throw const FormatException('کلید عمومی باید Base64 معتبر یا ۶۴ رقم هگزادسیمال باشد.');
    }
  }

  int _compareVersionNames(String left, String right) {
    final pattern = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+([0-9A-Za-z.-]+))?$');
    final a = pattern.firstMatch(left);
    final b = pattern.firstMatch(right);
    if (a == null || b == null) return left.compareTo(right);
    for (var i = 1; i <= 3; i++) {
      final comparison = int.parse(a.group(i)!).compareTo(int.parse(b.group(i)!));
      if (comparison != 0) return comparison;
    }
    final aPre = a.group(4);
    final bPre = b.group(4);
    if (aPre == null && bPre == null) return 0;
    if (aPre == null) return 1;
    if (bPre == null) return -1;
    return aPre.compareTo(bPre);
  }

  String _enabledStorageId(String pluginId) => 'michael.plugin.enabled.$pluginId';

  String _publisherKeyStorageId(String publisherId, String keyId) =>
      'michael.plugin.publisher.$publisherId.$keyId';

  void _ensureInitialized() {
    if (!_initialized) throw StateError('مدیر افزونه هنوز آماده نشده است.');
  }

  Future<void> dispose() async {
    for (final runtime in _runtimes.values) {
      await runtime.dispose();
    }
    _runtimes.clear();
  }
}
