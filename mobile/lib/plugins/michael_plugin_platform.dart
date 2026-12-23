import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'michael_plugin_hardware_host.dart';
import 'michael_plugin_installer.dart';
import 'michael_plugin_js_runtime.dart';
import 'michael_plugin_manifest.dart';
import 'michael_model_hub_registry.dart';
import 'michael_model_execution_bridge.dart';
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
  final MichaelModelHubRegistry modelHub = MichaelModelHubRegistry();
  final MichaelModelExecutionBridge modelExecutionBridge = MichaelModelExecutionBridge();
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final Map<String, MichaelManagedPlugin> _installed = {};
  final Map<String, MichaelPluginJsRuntime> _runtimes = {};
  final Map<String, Future<MichaelPluginJsRuntime>> _runtimeLoads = {};
  late Directory _root;
  late MichaelPluginInstaller _installer;
  bool _initialized = false;
  static const String _conversationStorageKey = 'michael_plugin_conversation_v1';

  bool get isInitialized => _initialized;
  List<MichaelManagedPlugin> get plugins =>
      _installed.values.toList(growable: false);

  /// Resolves an asset only from the verified, installed package of the
  /// requesting plugin. Relative paths and symlink escapes are rejected.
  Future<File?> resolvePluginAsset({
    required String pluginId,
    required String relativePath,
  }) async {
    _ensureInitialized();
    if (relativePath.trim().isEmpty ||
        relativePath.startsWith('/') ||
        relativePath.contains(String.fromCharCode(92)) ||
        relativePath.contains(':') ||
        relativePath.split('/').any((part) =>
            part.isEmpty || part == '.' || part == '..')) {
      throw ArgumentError.value(relativePath, 'relativePath', 'Unsafe plugin asset path.');
    }
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) return null;
    final file = File('${plugin.directory.path}/$relativePath');
    if (!await file.exists()) return null;
    final rootPath = await plugin.directory.resolveSymbolicLinks();
    final filePath = await file.resolveSymbolicLinks();
    if (!filePath.startsWith('$rootPath${Platform.pathSeparator}')) {
      throw const FormatException('Plugin asset resolves outside its signed package.');
    }
    return File(filePath);
  }

  void _syncModelProviders(MichaelManagedPlugin plugin) {
    modelHub.registerPlugin(
      pluginId: plugin.manifest.id,
      pluginName: plugin.manifest.name,
      enabled: plugin.enabled,
      contributions: plugin.manifest.modelProviders,
    );
    for (final provider in modelHub.providers) {
      if (provider.pluginId != plugin.manifest.id) continue;
      modelHub.setProviderState(
        provider.id,
        modelExecutionBridge.canExecute(provider.contribution)
            ? MichaelModelProviderState.ready
            : MichaelModelProviderState.installed,
      );
    }
  }

  String _modelSelectionKey(String role) => 'michael.model.selection.$role';

  Future<String?> loadModelSelection(String role) async {
    _ensureInitialized();
    if (!const {'general', 'knowledge', 'training'}.contains(role)) {
      throw ArgumentError.value(role, 'role', 'Unknown model selector role.');
    }
    return _secureStorage.read(key: _modelSelectionKey(role));
  }

  Future<void> selectModelProvider({
    required String role,
    required String providerId,
  }) async {
    _ensureInitialized();
    final matches = modelHub.providers
        .where((entry) => entry.id == providerId && entry.role == role)
        .toList(growable: false);
    final provider = matches.isEmpty ? null : matches.first;
    if (provider == null || !provider.selectable) {
      throw StateError('این موتور نصب یا آماده اجرا نیست.');
    }
    await _secureStorage.write(
      key: _modelSelectionKey(role),
      value: providerId,
    );
  }

  /// Registers a trusted native engine implementation and marks only
  /// compatible, signed providers as ready for selection.
  void registerModelRuntimeDriver(MichaelModelRuntimeDriver driver) {
    _ensureInitialized();
    modelExecutionBridge.registerDriver(driver);
    for (final provider in modelHub.providers) {
      if (modelExecutionBridge.canExecute(provider.contribution)) {
        modelHub.setProviderState(provider.id, MichaelModelProviderState.ready);
      }
    }
  }

  void unregisterModelRuntimeDriver(String engine) {
    _ensureInitialized();
    modelExecutionBridge.unregisterDriver(engine);
    for (final provider in modelHub.providers) {
      if (provider.contribution.runtime.engine == engine) {
        modelHub.setProviderState(
          provider.id,
          MichaelModelProviderState.installed,
        );
      }
    }
  }

  /// Streams tokens from a selected provider. The adapter can only transform
  /// a bounded JSON request; the host-owned driver performs all inference.
  Stream<String> streamModelCompletion({
    required String providerId,
    required String modelId,
    required String prompt,
    List<Map<String, String>> history = const <Map<String, String>>[],
    int maxTokens = 512,
    double temperature = 0.7,
  }) async* {
    _ensureInitialized();
    final matches = modelHub.providers
        .where((item) => item.id == providerId)
        .toList(growable: false);
    if (matches.length != 1) throw StateError('Unknown model provider.');
    final provider = matches.single;
    if (!provider.selectable) {
      throw StateError('مدل انتخاب‌شده هنوز آماده اجرا نیست.');
    }
    final plugin = _installed[provider.pluginId];
    if (plugin == null || !plugin.enabled) {
      throw StateError('افزونه مالک مدل نصب یا فعال نیست.');
    }
    final runtime = await _runtimeFor(plugin);
    await runtime.loadModelAdapter(
      contribution: provider.contribution,
      packageDirectory: plugin.directory,
    );
    final request = MichaelModelCompletionRequest(
      providerId: providerId,
      modelId: modelId,
      prompt: prompt,
      history: history,
      maxTokens: maxTokens,
      temperature: temperature,
    );
    yield* modelExecutionBridge.streamCompletion(
      provider: provider,
      request: request,
      adapter: runtime,
    );
  }

  // Per-task choices are explicit, local-only and validated again at use time.
  // This is a host API; no automatic download or runtime installation occurs.
  static const _trainingTasks = <String>{
    'dialogue', 'vocabulary', 'grammar', 'translation', 'review',
  };

  // Built-in names remain backwards compatible; plugins may also use
  // namespaced task IDs such as org.example.pronunciation.
  static bool _isTrainingTask(String task) =>
      _trainingTasks.contains(task) ||
      (task.length <= 96 &&
       RegExp(r'^[a-z0-9]+(?:[._-][a-z0-9]+)+
  Future<void> selectTrainingModel({
    required String task,
    required String providerId,
    required String modelId,
  }) async {
    _ensureInitialized();
    if (!_isTrainingTask(task)) {
      throw ArgumentError.value(task, 'task');
    }
    final matches = modelHub.providers.where((p) =>
      p.id == providerId && p.role == 'training' && p.selectable &&
      p.contribution.tasks.contains(task) &&
      p.contribution.runtime.execution == 'on-device' &&
      p.contribution.modelIds.contains(modelId) &&
      modelExecutionBridge.canExecute(p.contribution)).toList();
    if (matches.length != 1) {
      throw StateError('موتور محلی آموزش آماده اجرا نیست.');
    }
    await _secureStorage.write(
      key: 'michael.training.task.$task',
      value: jsonEncode({'providerId': providerId, 'modelId': modelId}),
    );
  }

  Stream<String> streamTrainingTask({
    required String task,
    required String prompt,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async* {
    _ensureInitialized();
    if (!_isTrainingTask(task)) {
      throw ArgumentError.value(task, 'task');
    }

    // A user-pinned task choice wins. Otherwise select the highest-priority
    // ready, enabled, on-device provider that explicitly supports this task.
    final saved = await _secureStorage.read(key: 'michael.training.task.$task');
    String? providerId;
    String? modelId;
    if (saved != null) {
      final selection = jsonDecode(saved);
      if (selection is! Map<String, dynamic> ||
          selection['providerId'] is! String ||
          selection['modelId'] is! String) {
        throw const FormatException('انتخاب موتور آموزش معتبر نیست.');
      }
      providerId = selection['providerId'] as String;
      modelId = selection['modelId'] as String;
    } else {
      final candidates = modelHub.providers.where((p) =>
        p.role == 'training' && p.selectable &&
        p.contribution.tasks.contains(task) &&
        p.contribution.runtime.execution == 'on-device' &&
        p.contribution.modelIds.isNotEmpty &&
        modelExecutionBridge.canExecute(p.contribution)).toList()
        ..sort((a, b) => a.contribution.priority.compareTo(b.contribution.priority));
      if (candidates.isEmpty) {
        throw StateError('برای این وظیفه هیچ موتور محلیِ آماده و سازگاری پیدا نشد.');
      }
      providerId = candidates.first.id;
      modelId = candidates.first.contribution.modelIds.first;
    }

    final resolvedProviderId = providerId;
    final resolvedModelId = modelId;
    if (resolvedProviderId == null || resolvedModelId == null) {
      throw StateError('انتخاب موتور محلی برای این وظیفه کامل نیست.');
    }
    final matches = modelHub.providers.where((p) =>
      p.id == resolvedProviderId && p.role == 'training' && p.selectable &&
      p.contribution.tasks.contains(task) &&
      p.contribution.runtime.execution == 'on-device' &&
      p.contribution.modelIds.contains(resolvedModelId) &&
      modelExecutionBridge.canExecute(p.contribution)).toList();
    if (matches.length != 1) {
      throw StateError('موتور محلی انتخاب‌شده برای این وظیفه دیگر آماده یا سازگار نیست.');
    }
    yield* streamModelCompletion(
      providerId: resolvedProviderId,
      modelId: resolvedModelId,
      prompt: '[task:$task] $prompt',
      history: history,
    );
  }

  /// Uses the stable role selection stored by the host.
  Stream<String> streamSelectedModelCompletion({
    required String role,
    required String prompt,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async* {
    final providerId = await loadModelSelection(role);
    if (providerId == null) {
      throw StateError('برای این نقش هنوز موتوری انتخاب نشده است.');
    }
    final provider = modelHub.providers
        .where((item) => item.id == providerId && item.role == role)
        .toList(growable: false);
    if (provider.length != 1 || provider.single.contribution.modelIds.isEmpty) {
      throw StateError('موتور ذخیره‌شده دیگر در دسترس نیست.');
    }
    yield* streamModelCompletion(
      providerId: providerId,
      modelId: provider.single.contribution.modelIds.first,
      prompt: prompt,
      history: history,
    );
  }

  void updateModelProviderReadiness(
    String providerId,
    MichaelModelProviderState state, {
    String? unavailableReason,
  }) {
    _ensureInitialized();
    modelHub.setProviderState(
      providerId,
      state,
      unavailableReason: unavailableReason,
    );
  }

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
          } catch (error) {
            // Platform-channel failures are not evidence of a corrupt plugin.
            // Propagate them so startup remains retryable instead of silently
            // marking every installed package as invalid.
            if (error is PlatformException || error is MissingPluginException) {
              rethrow;
            }
            // Keep genuinely invalid versions for recovery, but never register
            // or execute them.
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
    final manifest = MichaelPluginManifest.fromJson(decoded);
    for (final provider in manifest.modelProviders) {
      final adapterExists = archive.files.any((file) =>
          file.isFile && file.name == provider.adapter.entrypoint);
      if (!adapterExists) {
        throw FormatException('Model provider adapter file is missing: ${provider.adapter.entrypoint}');
      }
    }
    return manifest;
  }

  Future<MichaelManagedPlugin> installPackage(
    Uint8List packageBytes, {
    String? publisherPublicKeyBase64,
  }) async {
    _ensureInitialized();
    final manifest = inspectPackage(packageBytes);
    final previous = _installed[manifest.id];
    final previousSettings = previous == null
        ? <String, dynamic>{}
        : await _pluginSettings(manifest.id);
    final previousConversationEncoded =
        await _secureStorage.read(key: _conversationStorageKey);
    Map<String, dynamic>? previousConversationState;
    if (previousConversationEncoded != null) {
      try {
        final decoded = jsonDecode(previousConversationEncoded);
        if (decoded is Map<String, dynamic> &&
            decoded['pluginId'] == manifest.id &&
            decoded['state'] is Map<String, dynamic>) {
          previousConversationState =
              Map<String, dynamic>.from(decoded['state'] as Map);
        }
      } catch (_) {
        // Invalid stale state is not passed into an upgrade callback.
      }
    }
    final allSecureValuesBeforeUpgrade = await _secureStorage.readAll();
    final previousSettingStorage = <String, String>{};
    final previousSettingPrefix = 'michael.plugin.setting.${manifest.id}.';
    for (final entry in allSecureValuesBeforeUpgrade.entries) {
      if (entry.key.startsWith(previousSettingPrefix)) {
        previousSettingStorage[entry.key] = entry.value;
      }
    }
    final publisherStorageKey = _publisherKeyStorageId(
      manifest.publisherId,
      manifest.publisherKeyId,
    );
    final pinnedPublisherKey = await _secureStorage.read(key: publisherStorageKey);
    final suppliedKey = publisherPublicKeyBase64?.trim();
    final trustedKey = suppliedKey != null && suppliedKey.isNotEmpty
        ? suppliedKey
        : pinnedPublisherKey;
    if (trustedKey == null || trustedKey.isEmpty) {
      throw const FormatException('برای اولین نصب این ناشر، کلید عمومی معتبر لازم است.');
    }
    final keyBytes = _decodePublisherKey(trustedKey);
    if (keyBytes.length != 32) {
      throw const FormatException('کلید عمومی Ed25519 باید دقیقاً ۳۲ بایت باشد.');
    }
    final publicKey = SimplePublicKey(keyBytes, type: KeyPairType.ed25519);
    final algorithm = Ed25519();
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

    final wasEnabled = previous?.enabled ?? true;
    final runtime = wasEnabled ? MichaelPluginJsRuntime() : null;
    final previousRuntime = _runtimes[manifest.id];
    final enabledStorageKey = _enabledStorageId(manifest.id);
    final previousEnabledStorageValue = await _secureStorage.read(key: enabledStorageKey);
    var registrySwitched = false;
    var previousUnregistered = false;
    try {
      if (runtime != null) {
        await runtime.load(
          manifest: installed.manifest,
          packageDirectory: installed.directory,
        );
        if (previous != null) {
          await _migratePluginStateForUpgrade(
            manifest: installed.manifest,
            runtime: runtime,
            fromVersion: previous.manifest.version,
            oldSettings: previousSettings,
            oldConversationState: previousConversationState,
          );
        }
        await _restorePluginSettings(installed.manifest, runtime);
      }
      if (previous != null) {
        // Stop old code from holding hardware while the new signed version
        // takes over. A fresh version must request consent again.
        await hardwareHost?.releasePluginResources(manifest.id);
        await hardwareHost?.revokePluginGrants(manifest.id);
        registry.unregister(manifest.id);
        previousUnregistered = true;
      }
      registry.register(installed.manifest, enabled: wasEnabled);
      registrySwitched = true;
      if (runtime == null) {
        _runtimes.remove(manifest.id);
      } else {
        _runtimes[manifest.id] = runtime;
      }
      final managed = MichaelManagedPlugin(
        manifest: installed.manifest,
        directory: installed.directory,
        enabled: wasEnabled,
      );
      _installed[manifest.id] = managed;
      _syncModelProviders(managed);
      await _secureStorage.write(
        key: enabledStorageKey,
        value: wasEnabled ? 'true' : 'false',
      );
      if (pinnedPublisherKey == null) {
        await _secureStorage.write(
          key: publisherStorageKey,
          value: base64.encode(keyBytes),
        );
      }

      // Keep the previous signed version on disk as a recovery point. The
      // active registry points only at the new version; user settings remain
      // keyed by stable plugin ID and survive this replacement.
      try {
        await previousRuntime?.dispose();
      } catch (_) {
        // A stale interpreter must not roll back an already committed package.
      }
      return managed;
    } catch (_) {
      await runtime?.dispose();
      if (registrySwitched) registry.unregister(manifest.id);
      if (previous != null) {
        if (previousUnregistered || registrySwitched) {
          registry.register(previous.manifest, enabled: previous.enabled);
        }
        _installed[manifest.id] = previous;
        _syncModelProviders(previous);
        if (previousRuntime == null) {
          _runtimes.remove(manifest.id);
        } else {
          _runtimes[manifest.id] = previousRuntime;
        }
      } else {
        _installed.remove(manifest.id);
        modelHub.removePlugin(manifest.id);
        _runtimes.remove(manifest.id);
      }
      if (previousEnabledStorageValue == null) {
        await _secureStorage.delete(key: enabledStorageKey);
      } else {
        await _secureStorage.write(
          key: enabledStorageKey,
          value: previousEnabledStorageValue,
        );
      }
      if (pinnedPublisherKey == null) {
        await _secureStorage.delete(key: publisherStorageKey);
      }
      // A rejected migration must leave the old plugin's settings and active
      // conversation exactly as they were before the update attempt.
      final currentSecureValues = await _secureStorage.readAll();
      for (final key in currentSecureValues.keys) {
        if (key.startsWith(previousSettingPrefix) &&
            !previousSettingStorage.containsKey(key)) {
          await _secureStorage.delete(key: key);
        }
      }
      for (final entry in previousSettingStorage.entries) {
        await _secureStorage.write(key: entry.key, value: entry.value);
      }
      if (previousConversationEncoded == null) {
        await _secureStorage.delete(key: _conversationStorageKey);
      } else {
        await _secureStorage.write(
          key: _conversationStorageKey,
          value: previousConversationEncoded,
        );
      }
      await _installer.uninstall(manifest.id, manifest.version);
      rethrow;
    }
  }

  /// Load a plugin interpreter only when the user actually invokes that plugin.
  /// Native JavaScript runtimes are deliberately excluded from app startup:
  /// a plugin's native engine or entrypoint must never take down Michael's
  /// main screen before the user has asked to use the plugin.
  Future<MichaelPluginJsRuntime> _runtimeFor(MichaelManagedPlugin plugin) async {
    if (!plugin.enabled) throw StateError('Plugin is disabled.');
    final pluginId = plugin.manifest.id;
    final loaded = _runtimes[pluginId];
    if (loaded != null) return loaded;
    final pending = _runtimeLoads[pluginId];
    if (pending != null) return pending;

    final future = _createRuntime(plugin);
    _runtimeLoads[pluginId] = future;
    try {
      return await future;
    } finally {
      if (identical(_runtimeLoads[pluginId], future)) {
        _runtimeLoads.remove(pluginId);
      }
    }
  }

  Future<MichaelPluginJsRuntime> _createRuntime(MichaelManagedPlugin plugin) async {
    final runtime = MichaelPluginJsRuntime();
    try {
      await runtime.load(
        manifest: plugin.manifest,
        packageDirectory: plugin.directory,
      );
      await _restorePluginSettings(plugin.manifest, runtime);
      _runtimes[plugin.manifest.id] = runtime;
      return runtime;
    } catch (_) {
      await runtime.dispose();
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
    for (final provider in manifest.modelProviders) {
      final adapterFile = File('${directory.path}/${provider.adapter.entrypoint}');
      if (!await adapterFile.exists()) {
        throw FormatException('Installed model provider adapter is missing: ${provider.adapter.entrypoint}');
      }
    }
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
    // Startup verifies the signed manifest and every file checksum above, but
    // does not create a native JavaScript interpreter or execute plugin code.
    // The interpreter is created on first command/context/home action instead.
    final managed = MichaelManagedPlugin(
      manifest: manifest,
      directory: directory,
      enabled: enabled,
    );
    _syncModelProviders(managed);
    try {
      registry.register(manifest, enabled: enabled);
    } catch (_) {
      modelHub.removePlugin(manifest.id);
      rethrow;
    }
    _installed[manifest.id] = managed;
  }

  Future<String> executeCommand({
    required String pluginId,
    required String commandId,
    String? voiceDiagnostic,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) {
      return 'این افزونه نصب یا فعال نیست.';
    }
    try {
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeCommand(
        commandId,
        <String, dynamic>{
          'source': 'michael.voice',
          'locale': 'fa-IR',
          if (plugin.manifest.permissions.contains('storage.localKnowledge'))
            'approvedKnowledge': (await _readPluginKnowledge(pluginId)).take(80).toList(),
          if (voiceDiagnostic != null) 'voiceDiagnostic': voiceDiagnostic,
        },
        settings: await _pluginSettings(pluginId),
      );
      await _persistConversationResult(pluginId, result);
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
        finalResult = runtime.invokeHardwareResult(
              hardwareResults,
              context: <String, dynamic>{'stage': 'analysis', 'commandId': commandId},
            ) ??
            result;

        // A hardware-result callback may request one narrowly scoped follow-up
        // motion action. This enables perception -> steering without allowing
        // recursive plugin-controlled hardware chains.
        final followUpRequests = finalResult?['hardwareRequests'];
        if (followUpRequests != null) {
          if (followUpRequests is! List || followUpRequests.length > 1) {
            return 'افزونه بیش از یک فرمان حرکتی پیگیری درخواست کرد؛ میزبان آن را رد کرد.';
          }
          if (followUpRequests.isNotEmpty) {
            final request = followUpRequests.single;
            if (request is! Map<String, dynamic> ||
                request['capability'] != 'robot.motion.request' ||
                !const {'drive', 'stop'}.contains(request['operation'])) {
              return 'مرحله پیگیری فقط یک فرمان محدود حرکت یا توقف را می‌پذیرد.';
            }
            if (request['operation'] == 'drive') {
              final args = request['arguments'];
              final left = args is Map<String, dynamic> ? args['left'] : null;
              final right = args is Map<String, dynamic> ? args['right'] : null;
              if (left is! int || right is! int ||
                  left < -15 || left > 15 || right < -15 || right > 15) {
                return 'سرعت فرمان پیگیری باید عدد صحیحی بین ۱۵- تا ۱۵+ باشد.';
              }
            }
            final followUpResults = await host.executeRequests(
              manifest: plugin.manifest,
              requests: followUpRequests,
            );
            finalResult = runtime.invokeHardwareResult(
                  followUpResults,
                  context: <String, dynamic>{'stage': 'motion', 'commandId': commandId},
                ) ??
                finalResult;
            if (finalResult?['hardwareRequests'] != null) {
              return 'زنجیره فرمان سخت‌افزاری بیش از حد مجاز بود و متوقف شد.';
            }
          }
        }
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

  /// Runs a declared home-card action inside the owning plugin and returns
  /// its text to the existing main conversation. No plugin-specific logic lives
  /// in the host UI.
  Future<String?> activateHomeContribution({
    required String pluginId,
    required String contributionId,
    String? actionId,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) return null;
    final matches = plugin.manifest.homeContributions
        .where((item) => item.id == contributionId)
        .toList(growable: false);
    if (matches.length != 1) return null;
    if (!plugin.manifest.permissions.contains('home.registerWidget')) {
      return 'افزونه مجوز home.registerWidget را اعلام نکرده است.';
    }
    final contribution = matches.single;
    final selectedAction = actionId ?? contribution.id;
    if (selectedAction != contribution.id &&
        !contribution.components.any((component) =>
            component.type == 'button' && component.actionId == selectedAction)) {
      return 'این فرمان در رابط امضاشده افزونه تعریف نشده است.';
    }
    try {
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeHomeAction(
        contributionId: contribution.id,
        source: contribution.source,
        actionId: selectedAction,
        settings: await _pluginSettings(plugin.manifest.id),
      );
      final message = result?['message'];
      if (message is! String || message.trim().isEmpty) {
        return 'ابزار ${contribution.title} پاسخ متنی معتبری نداد.';
      }
      final safe = message.trim();
      return safe.length > 4000 ? safe.substring(0, 4000) : safe;
    } catch (error) {
      return 'اجرای ابزار ${contribution.title} ناموفق بود؛ مکالمه اصلی فعال می‌ماند. (${error.runtimeType})';
    }
  }

  /// Returns the effective settings for all enabled plugins. Stored values
  /// are JSON-validated again against the signed manifest on every read.
  Future<Map<String, Object?>> loadPluginSettings() async {
    _ensureInitialized();
    final values = <String, Object?>{};
    for (final plugin in _installed.values) {
      if (!plugin.enabled) continue;
      for (final setting in plugin.manifest.settingsContributions) {
        final key = _settingStorageKey(plugin.manifest.id, setting.id);
        final encoded = await _secureStorage.read(key: key);
        Object? value = setting.defaultValue;
        if (encoded != null) {
          try {
            final decoded = jsonDecode(encoded);
            if (_isValidSettingValue(setting, decoded)) {
              value = decoded;
            } else {
              await _secureStorage.delete(key: key);
            }
          } catch (_) {
            await _secureStorage.delete(key: key);
          }
        }
        values['${plugin.manifest.id}::${setting.id}'] = value;
      }
    }
    return Map.unmodifiable(values);
  }

  /// Validates, asks the owning plugin to accept, then securely persists a
  /// settings change. Plugin code never receives storage access.
  Future<String> updatePluginSetting({
    required String pluginId,
    required String settingId,
    required Object value,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) {
      throw StateError('افزونه برای تغییر تنظیمات فعال نیست.');
    }
    if (!plugin.manifest.permissions.contains('settings.registerField')) {
      throw StateError('افزونه مجوز ثبت تنظیمات را اعلام نکرده است.');
    }
    final matches = plugin.manifest.settingsContributions
        .where((item) => item.id == settingId)
        .toList(growable: false);
    if (matches.length != 1) {
      throw StateError('شناسه تنظیمات در manifest افزونه پیدا نشد یا تکراری است.');
    }
    final setting = matches.single;
    if (!_isValidSettingValue(setting, value)) {
      throw FormatException('مقدار تنظیم «${setting.label}» با نوع یا گزینه‌های مجاز سازگار نیست.');
    }
    final runtime = await _runtimeFor(plugin);
    final currentSettings = await _pluginSettings(pluginId);
    currentSettings[settingId] = value;
    final result = runtime.invokeSettingChanged(
      settingId: settingId,
      value: value,
      settings: currentSettings,
    );
    if (result != null && result['accepted'] == false) {
      final reason = result['message'];
      throw StateError(reason is String && reason.isNotEmpty
          ? (reason.length > 500 ? reason.substring(0, 500) : reason)
          : 'افزونه این تغییر را نپذیرفت.');
    }
    final effectiveValue = result != null && result.containsKey('value')
        ? result['value']
        : value;
    if (!_isValidSettingValue(setting, effectiveValue)) {
      throw const FormatException('افزونه مقدار تنظیم نامعتبر برگرداند؛ تغییر ذخیره نشد.');
    }
    final encoded = jsonEncode(effectiveValue);
    if (utf8.encode(encoded).length > 2048) {
      throw const FormatException('مقدار تنظیم بیش از حد مجاز است.');
    }
    await _secureStorage.write(
      key: _settingStorageKey(pluginId, settingId),
      value: encoded,
    );
    final message = result?['message'];
    return message is String && message.trim().isNotEmpty
        ? (message.trim().length > 500 ? message.trim().substring(0, 500) : message.trim())
        : 'تنظیم «${setting.label}» ذخیره شد.';
  }

  Future<void> _migratePluginStateForUpgrade({
    required MichaelPluginManifest manifest,
    required MichaelPluginJsRuntime runtime,
    required String fromVersion,
    required Map<String, dynamic> oldSettings,
    Map<String, dynamic>? oldConversationState,
  }) async {
    final result = runtime.invokeUpgrade(
      fromVersion: fromVersion,
      toVersion: manifest.version,
      settings: oldSettings,
      conversationState: oldConversationState,
    );
    final declaredSettings = <String, MichaelPluginSettingContribution>{
      for (final setting in manifest.settingsContributions) setting.id: setting,
    };
    // Stable setting IDs are retained automatically. Removed settings are
    // dropped unless the new plugin explicitly returns a migration snapshot.
    final migratedSettings = <String, dynamic>{
      for (final entry in oldSettings.entries)
        if (declaredSettings.containsKey(entry.key)) entry.key: entry.value,
    };
    if (result != null && result.containsKey('settings')) {
      final rawSettings = result['settings'];
      if (rawSettings is! Map<String, dynamic>) {
        throw const FormatException('Upgrade settings migration must return a JSON object.');
      }
      migratedSettings
        ..clear()
        ..addAll(rawSettings);
    }
    for (final entry in migratedSettings.entries) {
      final setting = declaredSettings[entry.key];
      if (setting == null) {
        throw FormatException('Upgrade returned an undeclared setting: ${entry.key}');
      }
      if (!_isValidSettingValue(setting, entry.value)) {
        throw FormatException('Upgrade returned an invalid value for setting: ${entry.key}');
      }
    }

    // Remove retired setting IDs and persist only values declared by the new
    // signed manifest. Stable IDs retain their values automatically.
    final oldStored = await _secureStorage.readAll();
    final prefix = 'michael.plugin.setting.${manifest.id}.';
    for (final key in oldStored.keys) {
      if (key.startsWith(prefix)) await _secureStorage.delete(key: key);
    }
    for (final setting in manifest.settingsContributions) {
      final value = migratedSettings[setting.id];
      if (value == null) continue;
      await _secureStorage.write(
        key: _settingStorageKey(manifest.id, setting.id),
        value: jsonEncode(value),
      );
    }

    if (result != null && result.containsKey('conversationState')) {
      if (oldConversationState == null) {
        throw const FormatException('Upgrade cannot create or replace a conversation that was not active for this plugin.');
      }
      final rawState = result['conversationState'];
      if (rawState == null) {
        await _secureStorage.delete(key: _conversationStorageKey);
      } else {
        if (rawState is! Map<String, dynamic>) {
          throw const FormatException('Upgrade conversationState must be a JSON object or null.');
        }
        final encoded = jsonEncode({'pluginId': manifest.id, 'state': rawState});
        if (utf8.encode(encoded).length > 16 * 1024) {
          throw const FormatException('Migrated plugin conversation state exceeds 16 KB.');
        }
        await _secureStorage.write(key: _conversationStorageKey, value: encoded);
      }
    }
  }

  Future<Map<String, dynamic>> _pluginSettings(String pluginId) async {
    final all = await loadPluginSettings();
    final prefix = '$pluginId::';
    return <String, dynamic>{
      for (final entry in all.entries)
        if (entry.key.startsWith(prefix))
          entry.key.substring(prefix.length): entry.value,
    };
  }

  bool _isValidSettingValue(
    MichaelPluginSettingContribution setting,
    Object? value,
  ) => switch (setting.kind) {
        'toggle' => value is bool,
        'text' => value is String && value.length <= 500,
        'number' => value is num && value.isFinite,
        'select' => value is String && setting.options.contains(value),
        _ => false,
      };

  Future<void> _restorePluginSettings(
    MichaelPluginManifest manifest,
    MichaelPluginJsRuntime runtime,
  ) async {
    final settings = <String, dynamic>{};
    final storedKeys = <String, String?>{};
    for (final setting in manifest.settingsContributions) {
      final key = _settingStorageKey(manifest.id, setting.id);
      final encoded = await _secureStorage.read(key: key);
      storedKeys[setting.id] = encoded;
      Object? value = setting.defaultValue;
      if (encoded != null) {
        try {
          final decoded = jsonDecode(encoded);
          if (_isValidSettingValue(setting, decoded)) {
            value = decoded;
          } else {
            await _secureStorage.delete(key: key);
            storedKeys[setting.id] = null;
          }
        } catch (_) {
          await _secureStorage.delete(key: key);
          storedKeys[setting.id] = null;
        }
      }
      if (value != null) settings[setting.id] = value;
    }

    // Restore a complete settings snapshot so dependent plugin settings are
    // deterministic regardless of the order in which fields were declared.
    for (final setting in manifest.settingsContributions) {
      final value = settings[setting.id];
      if (value == null) continue;
      final result = runtime.invokeSettingChanged(
        settingId: setting.id,
        value: value as Object,
        settings: settings,
      );
      if (result != null && result['accepted'] == false &&
          storedKeys[setting.id] != null) {
        final key = _settingStorageKey(manifest.id, setting.id);
        await _secureStorage.delete(key: key);
        final fallback = setting.defaultValue;
        if (fallback == null) {
          settings.remove(setting.id);
        } else {
          settings[setting.id] = fallback;
          runtime.invokeSettingChanged(
            settingId: setting.id,
            value: fallback,
            settings: settings,
          );
        }
      }
    }
  }

  String _settingStorageKey(String pluginId, String settingId) =>
      'michael.plugin.setting.$pluginId.$settingId';

  String _pluginKnowledgeFilePath(String pluginId) {
    final safeId = sha256.convert(utf8.encode(pluginId)).toString();
    return '${_root.path}/plugin-data/$safeId/knowledge.json';
  }

  Future<List<Map<String, dynamic>>> _readPluginKnowledge(
    String pluginId,
  ) async {
    final file = File(_pluginKnowledgeFilePath(pluginId));
    if (!await file.exists()) return <Map<String, dynamic>>[];
    final bytes = await file.readAsBytes();
    if (bytes.length > 5 * 1024 * 1024) {
      throw const FormatException('Local plugin knowledge database exceeds 5 MB.');
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic> ||
        decoded['schemaVersion'] != 1 ||
        decoded['records'] is! List) {
      throw const FormatException('Local plugin knowledge database is invalid.');
    }
    return (decoded['records'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .take(10000)
        .toList(growable: true);
  }

  /// Applies a narrowly-scoped, permission-gated local knowledge write.
  /// Plugins cannot choose paths, access other plugins' data, or write files.
  Future<void> _applyPluginStorageRequests(
    MichaelManagedPlugin plugin,
    dynamic rawRequests,
  ) async {
    if (rawRequests == null) return;
    if (!plugin.manifest.permissions.contains('storage.localKnowledge')) {
      throw StateError('Plugin did not declare storage.localKnowledge permission.');
    }
    if (rawRequests is! List || rawRequests.length > 4) {
      throw const FormatException('Plugin local storage requests are invalid.');
    }
    final records = await _readPluginKnowledge(plugin.manifest.id);
    for (final raw in rawRequests) {
      if (raw is! Map<String, dynamic> ||
          raw['operation'] != 'upsert' ||
          raw['collection'] != 'balochi-knowledge' ||
          raw['record'] is! Map<String, dynamic>) {
        throw const FormatException('Unsupported local knowledge operation.');
      }
      final input = Map<String, dynamic>.from(raw['record'] as Map);
      final word = input['word'];
      final meaning = input['meaning'];
      final pronunciation = input['pronunciation'];
      if (word is! String || word.trim().isEmpty || word.length > 200 ||
          meaning is! String || meaning.trim().isEmpty || meaning.length > 1000 ||
          (pronunciation != null &&
              (pronunciation is! String || pronunciation.length > 300))) {
        throw const FormatException('Approved Balochi entry has invalid fields.');
      }
      final normalized = '${word.trim().toLowerCase()}\n${meaning.trim().toLowerCase()}';
      final id = sha256.convert(utf8.encode(normalized)).toString();
      final record = <String, dynamic>{
        'id': id,
        'word': word.trim(),
        'meaning': meaning.trim(),
        if (pronunciation is String && pronunciation.trim().isNotEmpty)
          'pronunciation': pronunciation.trim(),
        'variant': 'مکرانی',
        'status': 'approved',
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
      final index = records.indexWhere((item) => item['id'] == id);
      if (index >= 0) {
        records[index] = record;
      } else {
        if (records.length >= 10000) {
          throw StateError('Local Balochi knowledge database is full.');
        }
        records.add(record);
      }
    }
    final file = File(_pluginKnowledgeFilePath(plugin.manifest.id));
    await file.parent.create(recursive: true);
    final encoded = jsonEncode({'schemaVersion': 1, 'records': records});
    final bytes = utf8.encode(encoded);
    if (bytes.length > 5 * 1024 * 1024) {
      throw const FormatException('Local plugin knowledge database exceeds 5 MB.');
    }
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  /// Collects bounded domain knowledge from enabled plugins for the main AI.
  Future<String> buildContextForMessage(String message) async {
    _ensureInitialized();
    final contributions = <String>[];
    var remaining = 8000;
    final normalized = message.toLowerCase();
    for (final plugin in _installed.values) {
      if (!plugin.enabled || plugin.manifest.contextContributions.isEmpty) continue;
      final relevant = plugin.manifest.contextContributions.any((item) => item.topics.any((topic) => normalized.contains(topic.toLowerCase())));
      try {
        final knowledge = await _readPluginKnowledge(plugin.manifest.id);
        // Prefer matching entries even beyond the first context window.
        final matches = knowledge.where((record) {
          final word = record['word'];
          return word is String && word.trim().length >= 2 &&
              normalized.contains(word.trim().toLowerCase());
        }).toList(growable: false);
        if (!relevant && matches.isEmpty) continue;
        final matchingIds = matches.map((record) => record['id']).toSet();
        final ordered = <Map<String, dynamic>>[
          ...matches,
          ...knowledge.where((record) => !matchingIds.contains(record['id'])),
        ];
        final runtime = await _runtimeFor(plugin);
        final result = runtime.invokeContext(message, knowledgeRecords: ordered);
        final context = result?['context'];
        if (context is! String || context.trim().isEmpty) continue;
        final safe = context.trim();
        final item = '- ${plugin.manifest.name}: ${safe.length > 4000 ? safe.substring(0, 4000) : safe}';
        if (item.length > remaining) break;
        contributions.add(item);
        remaining -= item.length;
      } catch (_) { continue; }
    }
    return contributions.join('\n');
  }

  Future<void> _persistConversationResult(String pluginId, Map<String, dynamic>? result) async {
    if (result == null || !result.containsKey('conversation')) return;
    final raw = result['conversation'];
    if (raw is! Map<String, dynamic>) throw const FormatException('Plugin conversation response must be an object.');
    if (raw['active'] != true) { await _secureStorage.delete(key: _conversationStorageKey); return; }
    final state = raw['state'];
    if (state is! Map<String, dynamic>) throw const FormatException('Active plugin conversation requires an object state.');
    final encoded = jsonEncode({'pluginId': pluginId, 'state': state});
    if (utf8.encode(encoded).length > 16 * 1024) throw const FormatException('Plugin conversation state exceeds 16 KB.');
    await _secureStorage.write(key: _conversationStorageKey, value: encoded);
  }

  /// Routes the next message in the main chat to the plugin that owns the active conversation.
  Future<String?> handleConversationMessage(String message) async {
    _ensureInitialized();
    final encoded = await _secureStorage.read(key: _conversationStorageKey);
    if (encoded == null) return null;
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic> || decoded['pluginId'] is! String || decoded['state'] is! Map<String, dynamic>) {
        await _secureStorage.delete(key: _conversationStorageKey); return null;
      }
      final pluginId = decoded['pluginId'] as String;
      final plugin = _installed[pluginId];
      if (plugin == null || !plugin.enabled) {
        await _secureStorage.delete(key: _conversationStorageKey); return null;
      }
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeConversationMessage(
        message,
        Map<String, dynamic>.from(decoded['state'] as Map),
        settings: await _pluginSettings(pluginId),
      );
      if (result == null) return null;
      var finalResult = result;
      await _applyPluginStorageRequests(plugin, result['storageRequests']);
      final rawRequests = result['hardwareRequests'];
      if (rawRequests != null) {
        if (rawRequests is! List) throw const FormatException('Plugin conversation hardware requests must be a list.');
        final host = hardwareHost;
        if (host == null) throw StateError('Plugin hardware host is unavailable.');
        final hardwareResults = await host.executeRequests(manifest: plugin.manifest, requests: rawRequests);
        final conversation = result['conversation'];
        final conversationState = conversation is Map<String, dynamic>
            ? conversation['state']
            : null;
        final callbackContext = conversationState is Map<String, dynamic>
            ? <String, dynamic>{
                'workflowStage': conversationState['stage'],
                'setup': conversationState['setup'],
              }
            : const <String, dynamic>{};
        finalResult = runtime.invokeHardwareResult(
          hardwareResults,
          context: callbackContext,
        ) ?? result;
      }
      await _persistConversationResult(pluginId, finalResult);
      final response = finalResult['message'] ?? result['message'];
      if (response is! String || response.trim().isEmpty) return 'افزونه ${plugin.manifest.name} پیام را دریافت کرد، اما پاسخ مکالمه‌ای معتبر نداد.';
      final safe = response.trim(); return safe.length > 4000 ? safe.substring(0, 4000) : safe;
    } catch (error) {
      await _secureStorage.delete(key: _conversationStorageKey);
      return 'ادامه مکالمه افزونه با خطا متوقف شد؛ گفتگوی اصلی مایکل فعال است. (${error.runtimeType})';
    }
  }

  Future<void> setEnabled(String pluginId, bool enabled) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null) throw StateError('افزونه نصب نشده است.');
    final storageKey = _enabledStorageId(pluginId);
    final previousStored = await _secureStorage.read(key: storageKey);
    final previousRuntime = _runtimes[pluginId];
    try {
      // Enabling is metadata-only. The native JavaScript runtime is loaded
      // only when a command or contribution is first invoked.
      // Persist first. If storage fails, the in-memory registry/runtime remain
      // unchanged and the caller can safely retry.
      await _secureStorage.write(
        key: storageKey,
        value: enabled ? 'true' : 'false',
      );
      registry.setEnabled(pluginId, enabled);

      if (!enabled) {
        final activeConversation = await _secureStorage.read(key: _conversationStorageKey);
        if (activeConversation != null && activeConversation.contains('"pluginId":"$pluginId"')) {
          await _secureStorage.delete(key: _conversationStorageKey);
        }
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

      final updatedPlugin = MichaelManagedPlugin(
        manifest: plugin.manifest,
        directory: plugin.directory,
        enabled: enabled,
      );
      _installed[pluginId] = updatedPlugin;
      _syncModelProviders(updatedPlugin);
    } catch (_) {
      // Restore persisted state if the registry/runtime transition failed.
      if (previousStored == null) {
        await _secureStorage.delete(key: storageKey);
      } else {
        await _secureStorage.write(key: storageKey, value: previousStored);
      }
      registry.setEnabled(pluginId, plugin.enabled);
      _syncModelProviders(plugin);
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
    final activeConversation = await _secureStorage.read(key: _conversationStorageKey);
    if (activeConversation != null && activeConversation.contains('"pluginId":"$pluginId"')) {
      await _secureStorage.delete(key: _conversationStorageKey);
    }
    final pendingRuntime = _runtimeLoads.remove(pluginId);
    if (pendingRuntime != null) {
      try { await pendingRuntime; } catch (_) { /* failed lazy load is already isolated */ }
    }
    await _runtimes.remove(pluginId)?.dispose();
    registry.unregister(pluginId);
    final pluginDirectory = Directory('${_root.path}/plugins/$pluginId');
    if (await pluginDirectory.exists()) {
      // Remove every retained version, including rollback packages, so an
      // uninstall cannot silently resurrect an older release at next startup.
      await pluginDirectory.delete(recursive: true);
    }
    _installed.remove(pluginId);
    modelHub.removePlugin(pluginId);
    await _secureStorage.delete(key: _enabledStorageId(pluginId));
    final storedValues = await _secureStorage.readAll();
    final settingPrefix = 'michael.plugin.setting.$pluginId.';
    for (final key in storedValues.keys) {
      if (key.startsWith(settingPrefix) ||
          key == 'michael.plugin.settings.$pluginId') {
        await _secureStorage.delete(key: key);
      }
    }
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
    final pending = _runtimeLoads.values.toList(growable: false);
    _runtimeLoads.clear();
    for (final load in pending) {
      try { await load; } catch (_) { /* startup/chat teardown must continue */ }
    }
    for (final runtime in _runtimes.values) {
      await runtime.dispose();
    }
    _runtimes.clear();
    await modelHub.dispose();
  }
}
).hasMatch(task));

  Future<void> selectTrainingModel({
    required String task,
    required String providerId,
    required String modelId,
  }) async {
    _ensureInitialized();
    if (!_isTrainingTask(task)) {
      throw ArgumentError.value(task, 'task');
    }
    final matches = modelHub.providers.where((p) =>
      p.id == providerId && p.role == 'training' && p.selectable &&
      p.contribution.tasks.contains(task) &&
      p.contribution.runtime.execution == 'on-device' &&
      p.contribution.modelIds.contains(modelId) &&
      modelExecutionBridge.canExecute(p.contribution)).toList();
    if (matches.length != 1) {
      throw StateError('موتور محلی آموزش آماده اجرا نیست.');
    }
    await _secureStorage.write(
      key: 'michael.training.task.$task',
      value: jsonEncode({'providerId': providerId, 'modelId': modelId}),
    );
  }

  Stream<String> streamTrainingTask({
    required String task,
    required String prompt,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async* {
    _ensureInitialized();
    if (!_isTrainingTask(task)) {
      throw ArgumentError.value(task, 'task');
    }

    // A user-pinned task choice wins. Otherwise select the highest-priority
    // ready, enabled, on-device provider that explicitly supports this task.
    final saved = await _secureStorage.read(key: 'michael.training.task.$task');
    String? providerId;
    String? modelId;
    if (saved != null) {
      final selection = jsonDecode(saved);
      if (selection is! Map<String, dynamic> ||
          selection['providerId'] is! String ||
          selection['modelId'] is! String) {
        throw const FormatException('انتخاب موتور آموزش معتبر نیست.');
      }
      providerId = selection['providerId'] as String;
      modelId = selection['modelId'] as String;
    } else {
      final candidates = modelHub.providers.where((p) =>
        p.role == 'training' && p.selectable &&
        p.contribution.tasks.contains(task) &&
        p.contribution.runtime.execution == 'on-device' &&
        p.contribution.modelIds.isNotEmpty &&
        modelExecutionBridge.canExecute(p.contribution)).toList()
        ..sort((a, b) => a.contribution.priority.compareTo(b.contribution.priority));
      if (candidates.isEmpty) {
        throw StateError('برای این وظیفه هیچ موتور محلیِ آماده و سازگاری پیدا نشد.');
      }
      providerId = candidates.first.id;
      modelId = candidates.first.contribution.modelIds.first;
    }

    final resolvedProviderId = providerId;
    final resolvedModelId = modelId;
    if (resolvedProviderId == null || resolvedModelId == null) {
      throw StateError('انتخاب موتور محلی برای این وظیفه کامل نیست.');
    }
    final matches = modelHub.providers.where((p) =>
      p.id == resolvedProviderId && p.role == 'training' && p.selectable &&
      p.contribution.tasks.contains(task) &&
      p.contribution.runtime.execution == 'on-device' &&
      p.contribution.modelIds.contains(resolvedModelId) &&
      modelExecutionBridge.canExecute(p.contribution)).toList();
    if (matches.length != 1) {
      throw StateError('موتور محلی انتخاب‌شده برای این وظیفه دیگر آماده یا سازگار نیست.');
    }
    yield* streamModelCompletion(
      providerId: resolvedProviderId,
      modelId: resolvedModelId,
      prompt: '[task:$task] $prompt',
      history: history,
    );
  }

  /// Uses the stable role selection stored by the host.
  Stream<String> streamSelectedModelCompletion({
    required String role,
    required String prompt,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async* {
    final providerId = await loadModelSelection(role);
    if (providerId == null) {
      throw StateError('برای این نقش هنوز موتوری انتخاب نشده است.');
    }
    final provider = modelHub.providers
        .where((item) => item.id == providerId && item.role == role)
        .toList(growable: false);
    if (provider.length != 1 || provider.single.contribution.modelIds.isEmpty) {
      throw StateError('موتور ذخیره‌شده دیگر در دسترس نیست.');
    }
    yield* streamModelCompletion(
      providerId: providerId,
      modelId: provider.single.contribution.modelIds.first,
      prompt: prompt,
      history: history,
    );
  }

  void updateModelProviderReadiness(
    String providerId,
    MichaelModelProviderState state, {
    String? unavailableReason,
  }) {
    _ensureInitialized();
    modelHub.setProviderState(
      providerId,
      state,
      unavailableReason: unavailableReason,
    );
  }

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
          } catch (error) {
            // Platform-channel failures are not evidence of a corrupt plugin.
            // Propagate them so startup remains retryable instead of silently
            // marking every installed package as invalid.
            if (error is PlatformException || error is MissingPluginException) {
              rethrow;
            }
            // Keep genuinely invalid versions for recovery, but never register
            // or execute them.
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
    final manifest = MichaelPluginManifest.fromJson(decoded);
    for (final provider in manifest.modelProviders) {
      final adapterExists = archive.files.any((file) =>
          file.isFile && file.name == provider.adapter.entrypoint);
      if (!adapterExists) {
        throw FormatException('Model provider adapter file is missing: ${provider.adapter.entrypoint}');
      }
    }
    return manifest;
  }

  Future<MichaelManagedPlugin> installPackage(
    Uint8List packageBytes, {
    String? publisherPublicKeyBase64,
  }) async {
    _ensureInitialized();
    final manifest = inspectPackage(packageBytes);
    final previous = _installed[manifest.id];
    final previousSettings = previous == null
        ? <String, dynamic>{}
        : await _pluginSettings(manifest.id);
    final previousConversationEncoded =
        await _secureStorage.read(key: _conversationStorageKey);
    Map<String, dynamic>? previousConversationState;
    if (previousConversationEncoded != null) {
      try {
        final decoded = jsonDecode(previousConversationEncoded);
        if (decoded is Map<String, dynamic> &&
            decoded['pluginId'] == manifest.id &&
            decoded['state'] is Map<String, dynamic>) {
          previousConversationState =
              Map<String, dynamic>.from(decoded['state'] as Map);
        }
      } catch (_) {
        // Invalid stale state is not passed into an upgrade callback.
      }
    }
    final allSecureValuesBeforeUpgrade = await _secureStorage.readAll();
    final previousSettingStorage = <String, String>{};
    final previousSettingPrefix = 'michael.plugin.setting.${manifest.id}.';
    for (final entry in allSecureValuesBeforeUpgrade.entries) {
      if (entry.key.startsWith(previousSettingPrefix)) {
        previousSettingStorage[entry.key] = entry.value;
      }
    }
    final publisherStorageKey = _publisherKeyStorageId(
      manifest.publisherId,
      manifest.publisherKeyId,
    );
    final pinnedPublisherKey = await _secureStorage.read(key: publisherStorageKey);
    final suppliedKey = publisherPublicKeyBase64?.trim();
    final trustedKey = suppliedKey != null && suppliedKey.isNotEmpty
        ? suppliedKey
        : pinnedPublisherKey;
    if (trustedKey == null || trustedKey.isEmpty) {
      throw const FormatException('برای اولین نصب این ناشر، کلید عمومی معتبر لازم است.');
    }
    final keyBytes = _decodePublisherKey(trustedKey);
    if (keyBytes.length != 32) {
      throw const FormatException('کلید عمومی Ed25519 باید دقیقاً ۳۲ بایت باشد.');
    }
    final publicKey = SimplePublicKey(keyBytes, type: KeyPairType.ed25519);
    final algorithm = Ed25519();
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

    final wasEnabled = previous?.enabled ?? true;
    final runtime = wasEnabled ? MichaelPluginJsRuntime() : null;
    final previousRuntime = _runtimes[manifest.id];
    final enabledStorageKey = _enabledStorageId(manifest.id);
    final previousEnabledStorageValue = await _secureStorage.read(key: enabledStorageKey);
    var registrySwitched = false;
    var previousUnregistered = false;
    try {
      if (runtime != null) {
        await runtime.load(
          manifest: installed.manifest,
          packageDirectory: installed.directory,
        );
        if (previous != null) {
          await _migratePluginStateForUpgrade(
            manifest: installed.manifest,
            runtime: runtime,
            fromVersion: previous.manifest.version,
            oldSettings: previousSettings,
            oldConversationState: previousConversationState,
          );
        }
        await _restorePluginSettings(installed.manifest, runtime);
      }
      if (previous != null) {
        // Stop old code from holding hardware while the new signed version
        // takes over. A fresh version must request consent again.
        await hardwareHost?.releasePluginResources(manifest.id);
        await hardwareHost?.revokePluginGrants(manifest.id);
        registry.unregister(manifest.id);
        previousUnregistered = true;
      }
      registry.register(installed.manifest, enabled: wasEnabled);
      registrySwitched = true;
      if (runtime == null) {
        _runtimes.remove(manifest.id);
      } else {
        _runtimes[manifest.id] = runtime;
      }
      final managed = MichaelManagedPlugin(
        manifest: installed.manifest,
        directory: installed.directory,
        enabled: wasEnabled,
      );
      _installed[manifest.id] = managed;
      _syncModelProviders(managed);
      await _secureStorage.write(
        key: enabledStorageKey,
        value: wasEnabled ? 'true' : 'false',
      );
      if (pinnedPublisherKey == null) {
        await _secureStorage.write(
          key: publisherStorageKey,
          value: base64.encode(keyBytes),
        );
      }

      // Keep the previous signed version on disk as a recovery point. The
      // active registry points only at the new version; user settings remain
      // keyed by stable plugin ID and survive this replacement.
      try {
        await previousRuntime?.dispose();
      } catch (_) {
        // A stale interpreter must not roll back an already committed package.
      }
      return managed;
    } catch (_) {
      await runtime?.dispose();
      if (registrySwitched) registry.unregister(manifest.id);
      if (previous != null) {
        if (previousUnregistered || registrySwitched) {
          registry.register(previous.manifest, enabled: previous.enabled);
        }
        _installed[manifest.id] = previous;
        _syncModelProviders(previous);
        if (previousRuntime == null) {
          _runtimes.remove(manifest.id);
        } else {
          _runtimes[manifest.id] = previousRuntime;
        }
      } else {
        _installed.remove(manifest.id);
        modelHub.removePlugin(manifest.id);
        _runtimes.remove(manifest.id);
      }
      if (previousEnabledStorageValue == null) {
        await _secureStorage.delete(key: enabledStorageKey);
      } else {
        await _secureStorage.write(
          key: enabledStorageKey,
          value: previousEnabledStorageValue,
        );
      }
      if (pinnedPublisherKey == null) {
        await _secureStorage.delete(key: publisherStorageKey);
      }
      // A rejected migration must leave the old plugin's settings and active
      // conversation exactly as they were before the update attempt.
      final currentSecureValues = await _secureStorage.readAll();
      for (final key in currentSecureValues.keys) {
        if (key.startsWith(previousSettingPrefix) &&
            !previousSettingStorage.containsKey(key)) {
          await _secureStorage.delete(key: key);
        }
      }
      for (final entry in previousSettingStorage.entries) {
        await _secureStorage.write(key: entry.key, value: entry.value);
      }
      if (previousConversationEncoded == null) {
        await _secureStorage.delete(key: _conversationStorageKey);
      } else {
        await _secureStorage.write(
          key: _conversationStorageKey,
          value: previousConversationEncoded,
        );
      }
      await _installer.uninstall(manifest.id, manifest.version);
      rethrow;
    }
  }

  /// Load a plugin interpreter only when the user actually invokes that plugin.
  /// Native JavaScript runtimes are deliberately excluded from app startup:
  /// a plugin's native engine or entrypoint must never take down Michael's
  /// main screen before the user has asked to use the plugin.
  Future<MichaelPluginJsRuntime> _runtimeFor(MichaelManagedPlugin plugin) async {
    if (!plugin.enabled) throw StateError('Plugin is disabled.');
    final pluginId = plugin.manifest.id;
    final loaded = _runtimes[pluginId];
    if (loaded != null) return loaded;
    final pending = _runtimeLoads[pluginId];
    if (pending != null) return pending;

    final future = _createRuntime(plugin);
    _runtimeLoads[pluginId] = future;
    try {
      return await future;
    } finally {
      if (identical(_runtimeLoads[pluginId], future)) {
        _runtimeLoads.remove(pluginId);
      }
    }
  }

  Future<MichaelPluginJsRuntime> _createRuntime(MichaelManagedPlugin plugin) async {
    final runtime = MichaelPluginJsRuntime();
    try {
      await runtime.load(
        manifest: plugin.manifest,
        packageDirectory: plugin.directory,
      );
      await _restorePluginSettings(plugin.manifest, runtime);
      _runtimes[plugin.manifest.id] = runtime;
      return runtime;
    } catch (_) {
      await runtime.dispose();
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
    for (final provider in manifest.modelProviders) {
      final adapterFile = File('${directory.path}/${provider.adapter.entrypoint}');
      if (!await adapterFile.exists()) {
        throw FormatException('Installed model provider adapter is missing: ${provider.adapter.entrypoint}');
      }
    }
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
    // Startup verifies the signed manifest and every file checksum above, but
    // does not create a native JavaScript interpreter or execute plugin code.
    // The interpreter is created on first command/context/home action instead.
    final managed = MichaelManagedPlugin(
      manifest: manifest,
      directory: directory,
      enabled: enabled,
    );
    _syncModelProviders(managed);
    try {
      registry.register(manifest, enabled: enabled);
    } catch (_) {
      modelHub.removePlugin(manifest.id);
      rethrow;
    }
    _installed[manifest.id] = managed;
  }

  Future<String> executeCommand({
    required String pluginId,
    required String commandId,
    String? voiceDiagnostic,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) {
      return 'این افزونه نصب یا فعال نیست.';
    }
    try {
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeCommand(
        commandId,
        <String, dynamic>{
          'source': 'michael.voice',
          'locale': 'fa-IR',
          if (plugin.manifest.permissions.contains('storage.localKnowledge'))
            'approvedKnowledge': (await _readPluginKnowledge(pluginId)).take(80).toList(),
          if (voiceDiagnostic != null) 'voiceDiagnostic': voiceDiagnostic,
        },
        settings: await _pluginSettings(pluginId),
      );
      await _persistConversationResult(pluginId, result);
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
        finalResult = runtime.invokeHardwareResult(
              hardwareResults,
              context: <String, dynamic>{'stage': 'analysis', 'commandId': commandId},
            ) ??
            result;

        // A hardware-result callback may request one narrowly scoped follow-up
        // motion action. This enables perception -> steering without allowing
        // recursive plugin-controlled hardware chains.
        final followUpRequests = finalResult?['hardwareRequests'];
        if (followUpRequests != null) {
          if (followUpRequests is! List || followUpRequests.length > 1) {
            return 'افزونه بیش از یک فرمان حرکتی پیگیری درخواست کرد؛ میزبان آن را رد کرد.';
          }
          if (followUpRequests.isNotEmpty) {
            final request = followUpRequests.single;
            if (request is! Map<String, dynamic> ||
                request['capability'] != 'robot.motion.request' ||
                !const {'drive', 'stop'}.contains(request['operation'])) {
              return 'مرحله پیگیری فقط یک فرمان محدود حرکت یا توقف را می‌پذیرد.';
            }
            if (request['operation'] == 'drive') {
              final args = request['arguments'];
              final left = args is Map<String, dynamic> ? args['left'] : null;
              final right = args is Map<String, dynamic> ? args['right'] : null;
              if (left is! int || right is! int ||
                  left < -15 || left > 15 || right < -15 || right > 15) {
                return 'سرعت فرمان پیگیری باید عدد صحیحی بین ۱۵- تا ۱۵+ باشد.';
              }
            }
            final followUpResults = await host.executeRequests(
              manifest: plugin.manifest,
              requests: followUpRequests,
            );
            finalResult = runtime.invokeHardwareResult(
                  followUpResults,
                  context: <String, dynamic>{'stage': 'motion', 'commandId': commandId},
                ) ??
                finalResult;
            if (finalResult?['hardwareRequests'] != null) {
              return 'زنجیره فرمان سخت‌افزاری بیش از حد مجاز بود و متوقف شد.';
            }
          }
        }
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

  /// Runs a declared home-card action inside the owning plugin and returns
  /// its text to the existing main conversation. No plugin-specific logic lives
  /// in the host UI.
  Future<String?> activateHomeContribution({
    required String pluginId,
    required String contributionId,
    String? actionId,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) return null;
    final matches = plugin.manifest.homeContributions
        .where((item) => item.id == contributionId)
        .toList(growable: false);
    if (matches.length != 1) return null;
    if (!plugin.manifest.permissions.contains('home.registerWidget')) {
      return 'افزونه مجوز home.registerWidget را اعلام نکرده است.';
    }
    final contribution = matches.single;
    final selectedAction = actionId ?? contribution.id;
    if (selectedAction != contribution.id &&
        !contribution.components.any((component) =>
            component.type == 'button' && component.actionId == selectedAction)) {
      return 'این فرمان در رابط امضاشده افزونه تعریف نشده است.';
    }
    try {
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeHomeAction(
        contributionId: contribution.id,
        source: contribution.source,
        actionId: selectedAction,
        settings: await _pluginSettings(plugin.manifest.id),
      );
      final message = result?['message'];
      if (message is! String || message.trim().isEmpty) {
        return 'ابزار ${contribution.title} پاسخ متنی معتبری نداد.';
      }
      final safe = message.trim();
      return safe.length > 4000 ? safe.substring(0, 4000) : safe;
    } catch (error) {
      return 'اجرای ابزار ${contribution.title} ناموفق بود؛ مکالمه اصلی فعال می‌ماند. (${error.runtimeType})';
    }
  }

  /// Returns the effective settings for all enabled plugins. Stored values
  /// are JSON-validated again against the signed manifest on every read.
  Future<Map<String, Object?>> loadPluginSettings() async {
    _ensureInitialized();
    final values = <String, Object?>{};
    for (final plugin in _installed.values) {
      if (!plugin.enabled) continue;
      for (final setting in plugin.manifest.settingsContributions) {
        final key = _settingStorageKey(plugin.manifest.id, setting.id);
        final encoded = await _secureStorage.read(key: key);
        Object? value = setting.defaultValue;
        if (encoded != null) {
          try {
            final decoded = jsonDecode(encoded);
            if (_isValidSettingValue(setting, decoded)) {
              value = decoded;
            } else {
              await _secureStorage.delete(key: key);
            }
          } catch (_) {
            await _secureStorage.delete(key: key);
          }
        }
        values['${plugin.manifest.id}::${setting.id}'] = value;
      }
    }
    return Map.unmodifiable(values);
  }

  /// Validates, asks the owning plugin to accept, then securely persists a
  /// settings change. Plugin code never receives storage access.
  Future<String> updatePluginSetting({
    required String pluginId,
    required String settingId,
    required Object value,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) {
      throw StateError('افزونه برای تغییر تنظیمات فعال نیست.');
    }
    if (!plugin.manifest.permissions.contains('settings.registerField')) {
      throw StateError('افزونه مجوز ثبت تنظیمات را اعلام نکرده است.');
    }
    final matches = plugin.manifest.settingsContributions
        .where((item) => item.id == settingId)
        .toList(growable: false);
    if (matches.length != 1) {
      throw StateError('شناسه تنظیمات در manifest افزونه پیدا نشد یا تکراری است.');
    }
    final setting = matches.single;
    if (!_isValidSettingValue(setting, value)) {
      throw FormatException('مقدار تنظیم «${setting.label}» با نوع یا گزینه‌های مجاز سازگار نیست.');
    }
    final runtime = await _runtimeFor(plugin);
    final currentSettings = await _pluginSettings(pluginId);
    currentSettings[settingId] = value;
    final result = runtime.invokeSettingChanged(
      settingId: settingId,
      value: value,
      settings: currentSettings,
    );
    if (result != null && result['accepted'] == false) {
      final reason = result['message'];
      throw StateError(reason is String && reason.isNotEmpty
          ? (reason.length > 500 ? reason.substring(0, 500) : reason)
          : 'افزونه این تغییر را نپذیرفت.');
    }
    final effectiveValue = result != null && result.containsKey('value')
        ? result['value']
        : value;
    if (!_isValidSettingValue(setting, effectiveValue)) {
      throw const FormatException('افزونه مقدار تنظیم نامعتبر برگرداند؛ تغییر ذخیره نشد.');
    }
    final encoded = jsonEncode(effectiveValue);
    if (utf8.encode(encoded).length > 2048) {
      throw const FormatException('مقدار تنظیم بیش از حد مجاز است.');
    }
    await _secureStorage.write(
      key: _settingStorageKey(pluginId, settingId),
      value: encoded,
    );
    final message = result?['message'];
    return message is String && message.trim().isNotEmpty
        ? (message.trim().length > 500 ? message.trim().substring(0, 500) : message.trim())
        : 'تنظیم «${setting.label}» ذخیره شد.';
  }

  Future<void> _migratePluginStateForUpgrade({
    required MichaelPluginManifest manifest,
    required MichaelPluginJsRuntime runtime,
    required String fromVersion,
    required Map<String, dynamic> oldSettings,
    Map<String, dynamic>? oldConversationState,
  }) async {
    final result = runtime.invokeUpgrade(
      fromVersion: fromVersion,
      toVersion: manifest.version,
      settings: oldSettings,
      conversationState: oldConversationState,
    );
    final declaredSettings = <String, MichaelPluginSettingContribution>{
      for (final setting in manifest.settingsContributions) setting.id: setting,
    };
    // Stable setting IDs are retained automatically. Removed settings are
    // dropped unless the new plugin explicitly returns a migration snapshot.
    final migratedSettings = <String, dynamic>{
      for (final entry in oldSettings.entries)
        if (declaredSettings.containsKey(entry.key)) entry.key: entry.value,
    };
    if (result != null && result.containsKey('settings')) {
      final rawSettings = result['settings'];
      if (rawSettings is! Map<String, dynamic>) {
        throw const FormatException('Upgrade settings migration must return a JSON object.');
      }
      migratedSettings
        ..clear()
        ..addAll(rawSettings);
    }
    for (final entry in migratedSettings.entries) {
      final setting = declaredSettings[entry.key];
      if (setting == null) {
        throw FormatException('Upgrade returned an undeclared setting: ${entry.key}');
      }
      if (!_isValidSettingValue(setting, entry.value)) {
        throw FormatException('Upgrade returned an invalid value for setting: ${entry.key}');
      }
    }

    // Remove retired setting IDs and persist only values declared by the new
    // signed manifest. Stable IDs retain their values automatically.
    final oldStored = await _secureStorage.readAll();
    final prefix = 'michael.plugin.setting.${manifest.id}.';
    for (final key in oldStored.keys) {
      if (key.startsWith(prefix)) await _secureStorage.delete(key: key);
    }
    for (final setting in manifest.settingsContributions) {
      final value = migratedSettings[setting.id];
      if (value == null) continue;
      await _secureStorage.write(
        key: _settingStorageKey(manifest.id, setting.id),
        value: jsonEncode(value),
      );
    }

    if (result != null && result.containsKey('conversationState')) {
      if (oldConversationState == null) {
        throw const FormatException('Upgrade cannot create or replace a conversation that was not active for this plugin.');
      }
      final rawState = result['conversationState'];
      if (rawState == null) {
        await _secureStorage.delete(key: _conversationStorageKey);
      } else {
        if (rawState is! Map<String, dynamic>) {
          throw const FormatException('Upgrade conversationState must be a JSON object or null.');
        }
        final encoded = jsonEncode({'pluginId': manifest.id, 'state': rawState});
        if (utf8.encode(encoded).length > 16 * 1024) {
          throw const FormatException('Migrated plugin conversation state exceeds 16 KB.');
        }
        await _secureStorage.write(key: _conversationStorageKey, value: encoded);
      }
    }
  }

  Future<Map<String, dynamic>> _pluginSettings(String pluginId) async {
    final all = await loadPluginSettings();
    final prefix = '$pluginId::';
    return <String, dynamic>{
      for (final entry in all.entries)
        if (entry.key.startsWith(prefix))
          entry.key.substring(prefix.length): entry.value,
    };
  }

  bool _isValidSettingValue(
    MichaelPluginSettingContribution setting,
    Object? value,
  ) => switch (setting.kind) {
        'toggle' => value is bool,
        'text' => value is String && value.length <= 500,
        'number' => value is num && value.isFinite,
        'select' => value is String && setting.options.contains(value),
        _ => false,
      };

  Future<void> _restorePluginSettings(
    MichaelPluginManifest manifest,
    MichaelPluginJsRuntime runtime,
  ) async {
    final settings = <String, dynamic>{};
    final storedKeys = <String, String?>{};
    for (final setting in manifest.settingsContributions) {
      final key = _settingStorageKey(manifest.id, setting.id);
      final encoded = await _secureStorage.read(key: key);
      storedKeys[setting.id] = encoded;
      Object? value = setting.defaultValue;
      if (encoded != null) {
        try {
          final decoded = jsonDecode(encoded);
          if (_isValidSettingValue(setting, decoded)) {
            value = decoded;
          } else {
            await _secureStorage.delete(key: key);
            storedKeys[setting.id] = null;
          }
        } catch (_) {
          await _secureStorage.delete(key: key);
          storedKeys[setting.id] = null;
        }
      }
      if (value != null) settings[setting.id] = value;
    }

    // Restore a complete settings snapshot so dependent plugin settings are
    // deterministic regardless of the order in which fields were declared.
    for (final setting in manifest.settingsContributions) {
      final value = settings[setting.id];
      if (value == null) continue;
      final result = runtime.invokeSettingChanged(
        settingId: setting.id,
        value: value as Object,
        settings: settings,
      );
      if (result != null && result['accepted'] == false &&
          storedKeys[setting.id] != null) {
        final key = _settingStorageKey(manifest.id, setting.id);
        await _secureStorage.delete(key: key);
        final fallback = setting.defaultValue;
        if (fallback == null) {
          settings.remove(setting.id);
        } else {
          settings[setting.id] = fallback;
          runtime.invokeSettingChanged(
            settingId: setting.id,
            value: fallback,
            settings: settings,
          );
        }
      }
    }
  }

  String _settingStorageKey(String pluginId, String settingId) =>
      'michael.plugin.setting.$pluginId.$settingId';

  String _pluginKnowledgeFilePath(String pluginId) {
    final safeId = sha256.convert(utf8.encode(pluginId)).toString();
    return '${_root.path}/plugin-data/$safeId/knowledge.json';
  }

  Future<List<Map<String, dynamic>>> _readPluginKnowledge(
    String pluginId,
  ) async {
    final file = File(_pluginKnowledgeFilePath(pluginId));
    if (!await file.exists()) return <Map<String, dynamic>>[];
    final bytes = await file.readAsBytes();
    if (bytes.length > 5 * 1024 * 1024) {
      throw const FormatException('Local plugin knowledge database exceeds 5 MB.');
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic> ||
        decoded['schemaVersion'] != 1 ||
        decoded['records'] is! List) {
      throw const FormatException('Local plugin knowledge database is invalid.');
    }
    return (decoded['records'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .take(10000)
        .toList(growable: true);
  }

  /// Applies a narrowly-scoped, permission-gated local knowledge write.
  /// Plugins cannot choose paths, access other plugins' data, or write files.
  Future<void> _applyPluginStorageRequests(
    MichaelManagedPlugin plugin,
    dynamic rawRequests,
  ) async {
    if (rawRequests == null) return;
    if (!plugin.manifest.permissions.contains('storage.localKnowledge')) {
      throw StateError('Plugin did not declare storage.localKnowledge permission.');
    }
    if (rawRequests is! List || rawRequests.length > 4) {
      throw const FormatException('Plugin local storage requests are invalid.');
    }
    final records = await _readPluginKnowledge(plugin.manifest.id);
    for (final raw in rawRequests) {
      if (raw is! Map<String, dynamic> ||
          raw['operation'] != 'upsert' ||
          raw['collection'] != 'balochi-knowledge' ||
          raw['record'] is! Map<String, dynamic>) {
        throw const FormatException('Unsupported local knowledge operation.');
      }
      final input = Map<String, dynamic>.from(raw['record'] as Map);
      final word = input['word'];
      final meaning = input['meaning'];
      final pronunciation = input['pronunciation'];
      if (word is! String || word.trim().isEmpty || word.length > 200 ||
          meaning is! String || meaning.trim().isEmpty || meaning.length > 1000 ||
          (pronunciation != null &&
              (pronunciation is! String || pronunciation.length > 300))) {
        throw const FormatException('Approved Balochi entry has invalid fields.');
      }
      final normalized = '${word.trim().toLowerCase()}\n${meaning.trim().toLowerCase()}';
      final id = sha256.convert(utf8.encode(normalized)).toString();
      final record = <String, dynamic>{
        'id': id,
        'word': word.trim(),
        'meaning': meaning.trim(),
        if (pronunciation is String && pronunciation.trim().isNotEmpty)
          'pronunciation': pronunciation.trim(),
        'variant': 'مکرانی',
        'status': 'approved',
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
      final index = records.indexWhere((item) => item['id'] == id);
      if (index >= 0) {
        records[index] = record;
      } else {
        if (records.length >= 10000) {
          throw const StateError('Local Balochi knowledge database is full.');
        }
        records.add(record);
      }
    }
    final file = File(_pluginKnowledgeFilePath(plugin.manifest.id));
    await file.parent.create(recursive: true);
    final encoded = jsonEncode({'schemaVersion': 1, 'records': records});
    final bytes = utf8.encode(encoded);
    if (bytes.length > 5 * 1024 * 1024) {
      throw const FormatException('Local plugin knowledge database exceeds 5 MB.');
    }
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  /// Collects bounded domain knowledge from enabled plugins for the main AI.
  Future<String> buildContextForMessage(String message) async {
    _ensureInitialized();
    final contributions = <String>[];
    var remaining = 8000;
    final normalized = message.toLowerCase();
    for (final plugin in _installed.values) {
      if (!plugin.enabled || plugin.manifest.contextContributions.isEmpty) continue;
      final relevant = plugin.manifest.contextContributions.any((item) => item.topics.any((topic) => normalized.contains(topic.toLowerCase())));
      try {
        final knowledge = await _readPluginKnowledge(plugin.manifest.id);
        // Prefer matching entries even beyond the first context window.
        final matches = knowledge.where((record) {
          final word = record['word'];
          return word is String && word.trim().length >= 2 &&
              normalized.contains(word.trim().toLowerCase());
        }).toList(growable: false);
        if (!relevant && matches.isEmpty) continue;
        final matchingIds = matches.map((record) => record['id']).toSet();
        final ordered = <Map<String, dynamic>>[
          ...matches,
          ...knowledge.where((record) => !matchingIds.contains(record['id'])),
        ];
        final runtime = await _runtimeFor(plugin);
        final result = runtime.invokeContext(message, knowledgeRecords: ordered);
        final context = result?['context'];
        if (context is! String || context.trim().isEmpty) continue;
        final safe = context.trim();
        final item = '- ${plugin.manifest.name}: ${safe.length > 4000 ? safe.substring(0, 4000) : safe}';
        if (item.length > remaining) break;
        contributions.add(item);
        remaining -= item.length;
      } catch (_) { continue; }
    }
    return contributions.join('\n');
  }

  Future<void> _persistConversationResult(String pluginId, Map<String, dynamic>? result) async {
    if (result == null || !result.containsKey('conversation')) return;
    final raw = result['conversation'];
    if (raw is! Map<String, dynamic>) throw const FormatException('Plugin conversation response must be an object.');
    if (raw['active'] != true) { await _secureStorage.delete(key: _conversationStorageKey); return; }
    final state = raw['state'];
    if (state is! Map<String, dynamic>) throw const FormatException('Active plugin conversation requires an object state.');
    final encoded = jsonEncode({'pluginId': pluginId, 'state': state});
    if (utf8.encode(encoded).length > 16 * 1024) throw const FormatException('Plugin conversation state exceeds 16 KB.');
    await _secureStorage.write(key: _conversationStorageKey, value: encoded);
  }

  /// Routes the next message in the main chat to the plugin that owns the active conversation.
  Future<String?> handleConversationMessage(String message) async {
    _ensureInitialized();
    final encoded = await _secureStorage.read(key: _conversationStorageKey);
    if (encoded == null) return null;
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic> || decoded['pluginId'] is! String || decoded['state'] is! Map<String, dynamic>) {
        await _secureStorage.delete(key: _conversationStorageKey); return null;
      }
      final pluginId = decoded['pluginId'] as String;
      final plugin = _installed[pluginId];
      if (plugin == null || !plugin.enabled) {
        await _secureStorage.delete(key: _conversationStorageKey); return null;
      }
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeConversationMessage(
        message,
        Map<String, dynamic>.from(decoded['state'] as Map),
        settings: await _pluginSettings(pluginId),
      );
      if (result == null) return null;
      var finalResult = result;
      await _applyPluginStorageRequests(plugin, result['storageRequests']);
      final rawRequests = result['hardwareRequests'];
      if (rawRequests != null) {
        if (rawRequests is! List) throw const FormatException('Plugin conversation hardware requests must be a list.');
        final host = hardwareHost;
        if (host == null) throw StateError('Plugin hardware host is unavailable.');
        final hardwareResults = await host.executeRequests(manifest: plugin.manifest, requests: rawRequests);
        final conversation = result['conversation'];
        final conversationState = conversation is Map<String, dynamic>
            ? conversation['state']
            : null;
        final callbackContext = conversationState is Map<String, dynamic>
            ? <String, dynamic>{
                'workflowStage': conversationState['stage'],
                'setup': conversationState['setup'],
              }
            : const <String, dynamic>{};
        finalResult = runtime.invokeHardwareResult(
          hardwareResults,
          context: callbackContext,
        ) ?? result;
      }
      await _persistConversationResult(pluginId, finalResult);
      final response = finalResult['message'] ?? result['message'];
      if (response is! String || response.trim().isEmpty) return 'افزونه ${plugin.manifest.name} پیام را دریافت کرد، اما پاسخ مکالمه‌ای معتبر نداد.';
      final safe = response.trim(); return safe.length > 4000 ? safe.substring(0, 4000) : safe;
    } catch (error) {
      await _secureStorage.delete(key: _conversationStorageKey);
      return 'ادامه مکالمه افزونه با خطا متوقف شد؛ گفتگوی اصلی مایکل فعال است. (${error.runtimeType})';
    }
  }

  Future<void> setEnabled(String pluginId, bool enabled) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null) throw StateError('افزونه نصب نشده است.');
    final storageKey = _enabledStorageId(pluginId);
    final previousStored = await _secureStorage.read(key: storageKey);
    final previousRuntime = _runtimes[pluginId];
    try {
      // Enabling is metadata-only. The native JavaScript runtime is loaded
      // only when a command or contribution is first invoked.
      // Persist first. If storage fails, the in-memory registry/runtime remain
      // unchanged and the caller can safely retry.
      await _secureStorage.write(
        key: storageKey,
        value: enabled ? 'true' : 'false',
      );
      registry.setEnabled(pluginId, enabled);

      if (!enabled) {
        final activeConversation = await _secureStorage.read(key: _conversationStorageKey);
        if (activeConversation != null && activeConversation.contains('"pluginId":"$pluginId"')) {
          await _secureStorage.delete(key: _conversationStorageKey);
        }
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

      final updatedPlugin = MichaelManagedPlugin(
        manifest: plugin.manifest,
        directory: plugin.directory,
        enabled: enabled,
      );
      _installed[pluginId] = updatedPlugin;
      _syncModelProviders(updatedPlugin);
    } catch (_) {
      // Restore persisted state if the registry/runtime transition failed.
      if (previousStored == null) {
        await _secureStorage.delete(key: storageKey);
      } else {
        await _secureStorage.write(key: storageKey, value: previousStored);
      }
      registry.setEnabled(pluginId, plugin.enabled);
      _syncModelProviders(plugin);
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
    final activeConversation = await _secureStorage.read(key: _conversationStorageKey);
    if (activeConversation != null && activeConversation.contains('"pluginId":"$pluginId"')) {
      await _secureStorage.delete(key: _conversationStorageKey);
    }
    final pendingRuntime = _runtimeLoads.remove(pluginId);
    if (pendingRuntime != null) {
      try { await pendingRuntime; } catch (_) { /* failed lazy load is already isolated */ }
    }
    await _runtimes.remove(pluginId)?.dispose();
    registry.unregister(pluginId);
    final pluginDirectory = Directory('${_root.path}/plugins/$pluginId');
    if (await pluginDirectory.exists()) {
      // Remove every retained version, including rollback packages, so an
      // uninstall cannot silently resurrect an older release at next startup.
      await pluginDirectory.delete(recursive: true);
    }
    _installed.remove(pluginId);
    modelHub.removePlugin(pluginId);
    await _secureStorage.delete(key: _enabledStorageId(pluginId));
    final storedValues = await _secureStorage.readAll();
    final settingPrefix = 'michael.plugin.setting.$pluginId.';
    for (final key in storedValues.keys) {
      if (key.startsWith(settingPrefix) ||
          key == 'michael.plugin.settings.$pluginId') {
        await _secureStorage.delete(key: key);
      }
    }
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
    final pending = _runtimeLoads.values.toList(growable: false);
    _runtimeLoads.clear();
    for (final load in pending) {
      try { await load; } catch (_) { /* startup/chat teardown must continue */ }
    }
    for (final runtime in _runtimes.values) {
      await runtime.dispose();
    }
    _runtimes.clear();
    await modelHub.dispose();
  }
}
).hasMatch(task));

  Future<void> selectTrainingModel({
    required String task,
    required String providerId,
    required String modelId,
  }) async {
    _ensureInitialized();
    if (!_isTrainingTask(task)) {
      throw ArgumentError.value(task, 'task');
    }
    final matches = modelHub.providers.where((p) =>
      p.id == providerId && p.role == 'training' && p.selectable &&
      p.contribution.tasks.contains(task) &&
      p.contribution.runtime.execution == 'on-device' &&
      p.contribution.modelIds.contains(modelId) &&
      modelExecutionBridge.canExecute(p.contribution)).toList();
    if (matches.length != 1) {
      throw StateError('موتور محلی آموزش آماده اجرا نیست.');
    }
    await _secureStorage.write(
      key: 'michael.training.task.$task',
      value: jsonEncode({'providerId': providerId, 'modelId': modelId}),
    );
  }

  Stream<String> streamTrainingTask({
    required String task,
    required String prompt,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async* {
    _ensureInitialized();
    if (!_isTrainingTask(task)) {
      throw ArgumentError.value(task, 'task');
    }

    // A user-pinned task choice wins. Otherwise select the highest-priority
    // ready, enabled, on-device provider that explicitly supports this task.
    final saved = await _secureStorage.read(key: 'michael.training.task.$task');
    String? providerId;
    String? modelId;
    if (saved != null) {
      final selection = jsonDecode(saved);
      if (selection is! Map<String, dynamic> ||
          selection['providerId'] is! String ||
          selection['modelId'] is! String) {
        throw const FormatException('انتخاب موتور آموزش معتبر نیست.');
      }
      providerId = selection['providerId'] as String;
      modelId = selection['modelId'] as String;
    } else {
      final candidates = modelHub.providers.where((p) =>
        p.role == 'training' && p.selectable &&
        p.contribution.tasks.contains(task) &&
        p.contribution.runtime.execution == 'on-device' &&
        p.contribution.modelIds.isNotEmpty &&
        modelExecutionBridge.canExecute(p.contribution)).toList()
        ..sort((a, b) => a.contribution.priority.compareTo(b.contribution.priority));
      if (candidates.isEmpty) {
        throw StateError('برای این وظیفه هیچ موتور محلیِ آماده و سازگاری پیدا نشد.');
      }
      providerId = candidates.first.id;
      modelId = candidates.first.contribution.modelIds.first;
    }

    final resolvedProviderId = providerId;
    final resolvedModelId = modelId;
    if (resolvedProviderId == null || resolvedModelId == null) {
      throw StateError('انتخاب موتور محلی برای این وظیفه کامل نیست.');
    }
    final matches = modelHub.providers.where((p) =>
      p.id == resolvedProviderId && p.role == 'training' && p.selectable &&
      p.contribution.tasks.contains(task) &&
      p.contribution.runtime.execution == 'on-device' &&
      p.contribution.modelIds.contains(resolvedModelId) &&
      modelExecutionBridge.canExecute(p.contribution)).toList();
    if (matches.length != 1) {
      throw StateError('موتور محلی انتخاب‌شده برای این وظیفه دیگر آماده یا سازگار نیست.');
    }
    yield* streamModelCompletion(
      providerId: resolvedProviderId,
      modelId: resolvedModelId,
      prompt: '[task:$task] $prompt',
      history: history,
    );
  }

  /// Uses the stable role selection stored by the host.
  Stream<String> streamSelectedModelCompletion({
    required String role,
    required String prompt,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async* {
    final providerId = await loadModelSelection(role);
    if (providerId == null) {
      throw StateError('برای این نقش هنوز موتوری انتخاب نشده است.');
    }
    final provider = modelHub.providers
        .where((item) => item.id == providerId && item.role == role)
        .toList(growable: false);
    if (provider.length != 1 || provider.single.contribution.modelIds.isEmpty) {
      throw StateError('موتور ذخیره‌شده دیگر در دسترس نیست.');
    }
    yield* streamModelCompletion(
      providerId: providerId,
      modelId: provider.single.contribution.modelIds.first,
      prompt: prompt,
      history: history,
    );
  }

  void updateModelProviderReadiness(
    String providerId,
    MichaelModelProviderState state, {
    String? unavailableReason,
  }) {
    _ensureInitialized();
    modelHub.setProviderState(
      providerId,
      state,
      unavailableReason: unavailableReason,
    );
  }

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
          } catch (error) {
            // Platform-channel failures are not evidence of a corrupt plugin.
            // Propagate them so startup remains retryable instead of silently
            // marking every installed package as invalid.
            if (error is PlatformException || error is MissingPluginException) {
              rethrow;
            }
            // Keep genuinely invalid versions for recovery, but never register
            // or execute them.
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
    final manifest = MichaelPluginManifest.fromJson(decoded);
    for (final provider in manifest.modelProviders) {
      final adapterExists = archive.files.any((file) =>
          file.isFile && file.name == provider.adapter.entrypoint);
      if (!adapterExists) {
        throw FormatException('Model provider adapter file is missing: ${provider.adapter.entrypoint}');
      }
    }
    return manifest;
  }

  Future<MichaelManagedPlugin> installPackage(
    Uint8List packageBytes, {
    String? publisherPublicKeyBase64,
  }) async {
    _ensureInitialized();
    final manifest = inspectPackage(packageBytes);
    final previous = _installed[manifest.id];
    final previousSettings = previous == null
        ? <String, dynamic>{}
        : await _pluginSettings(manifest.id);
    final previousConversationEncoded =
        await _secureStorage.read(key: _conversationStorageKey);
    Map<String, dynamic>? previousConversationState;
    if (previousConversationEncoded != null) {
      try {
        final decoded = jsonDecode(previousConversationEncoded);
        if (decoded is Map<String, dynamic> &&
            decoded['pluginId'] == manifest.id &&
            decoded['state'] is Map<String, dynamic>) {
          previousConversationState =
              Map<String, dynamic>.from(decoded['state'] as Map);
        }
      } catch (_) {
        // Invalid stale state is not passed into an upgrade callback.
      }
    }
    final allSecureValuesBeforeUpgrade = await _secureStorage.readAll();
    final previousSettingStorage = <String, String>{};
    final previousSettingPrefix = 'michael.plugin.setting.${manifest.id}.';
    for (final entry in allSecureValuesBeforeUpgrade.entries) {
      if (entry.key.startsWith(previousSettingPrefix)) {
        previousSettingStorage[entry.key] = entry.value;
      }
    }
    final publisherStorageKey = _publisherKeyStorageId(
      manifest.publisherId,
      manifest.publisherKeyId,
    );
    final pinnedPublisherKey = await _secureStorage.read(key: publisherStorageKey);
    final suppliedKey = publisherPublicKeyBase64?.trim();
    final trustedKey = suppliedKey != null && suppliedKey.isNotEmpty
        ? suppliedKey
        : pinnedPublisherKey;
    if (trustedKey == null || trustedKey.isEmpty) {
      throw const FormatException('برای اولین نصب این ناشر، کلید عمومی معتبر لازم است.');
    }
    final keyBytes = _decodePublisherKey(trustedKey);
    if (keyBytes.length != 32) {
      throw const FormatException('کلید عمومی Ed25519 باید دقیقاً ۳۲ بایت باشد.');
    }
    final publicKey = SimplePublicKey(keyBytes, type: KeyPairType.ed25519);
    final algorithm = Ed25519();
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

    final wasEnabled = previous?.enabled ?? true;
    final runtime = wasEnabled ? MichaelPluginJsRuntime() : null;
    final previousRuntime = _runtimes[manifest.id];
    final enabledStorageKey = _enabledStorageId(manifest.id);
    final previousEnabledStorageValue = await _secureStorage.read(key: enabledStorageKey);
    var registrySwitched = false;
    var previousUnregistered = false;
    try {
      if (runtime != null) {
        await runtime.load(
          manifest: installed.manifest,
          packageDirectory: installed.directory,
        );
        if (previous != null) {
          await _migratePluginStateForUpgrade(
            manifest: installed.manifest,
            runtime: runtime,
            fromVersion: previous.manifest.version,
            oldSettings: previousSettings,
            oldConversationState: previousConversationState,
          );
        }
        await _restorePluginSettings(installed.manifest, runtime);
      }
      if (previous != null) {
        // Stop old code from holding hardware while the new signed version
        // takes over. A fresh version must request consent again.
        await hardwareHost?.releasePluginResources(manifest.id);
        await hardwareHost?.revokePluginGrants(manifest.id);
        registry.unregister(manifest.id);
        previousUnregistered = true;
      }
      registry.register(installed.manifest, enabled: wasEnabled);
      registrySwitched = true;
      if (runtime == null) {
        _runtimes.remove(manifest.id);
      } else {
        _runtimes[manifest.id] = runtime;
      }
      final managed = MichaelManagedPlugin(
        manifest: installed.manifest,
        directory: installed.directory,
        enabled: wasEnabled,
      );
      _installed[manifest.id] = managed;
      _syncModelProviders(managed);
      await _secureStorage.write(
        key: enabledStorageKey,
        value: wasEnabled ? 'true' : 'false',
      );
      if (pinnedPublisherKey == null) {
        await _secureStorage.write(
          key: publisherStorageKey,
          value: base64.encode(keyBytes),
        );
      }

      // Keep the previous signed version on disk as a recovery point. The
      // active registry points only at the new version; user settings remain
      // keyed by stable plugin ID and survive this replacement.
      try {
        await previousRuntime?.dispose();
      } catch (_) {
        // A stale interpreter must not roll back an already committed package.
      }
      return managed;
    } catch (_) {
      await runtime?.dispose();
      if (registrySwitched) registry.unregister(manifest.id);
      if (previous != null) {
        if (previousUnregistered || registrySwitched) {
          registry.register(previous.manifest, enabled: previous.enabled);
        }
        _installed[manifest.id] = previous;
        _syncModelProviders(previous);
        if (previousRuntime == null) {
          _runtimes.remove(manifest.id);
        } else {
          _runtimes[manifest.id] = previousRuntime;
        }
      } else {
        _installed.remove(manifest.id);
        modelHub.removePlugin(manifest.id);
        _runtimes.remove(manifest.id);
      }
      if (previousEnabledStorageValue == null) {
        await _secureStorage.delete(key: enabledStorageKey);
      } else {
        await _secureStorage.write(
          key: enabledStorageKey,
          value: previousEnabledStorageValue,
        );
      }
      if (pinnedPublisherKey == null) {
        await _secureStorage.delete(key: publisherStorageKey);
      }
      // A rejected migration must leave the old plugin's settings and active
      // conversation exactly as they were before the update attempt.
      final currentSecureValues = await _secureStorage.readAll();
      for (final key in currentSecureValues.keys) {
        if (key.startsWith(previousSettingPrefix) &&
            !previousSettingStorage.containsKey(key)) {
          await _secureStorage.delete(key: key);
        }
      }
      for (final entry in previousSettingStorage.entries) {
        await _secureStorage.write(key: entry.key, value: entry.value);
      }
      if (previousConversationEncoded == null) {
        await _secureStorage.delete(key: _conversationStorageKey);
      } else {
        await _secureStorage.write(
          key: _conversationStorageKey,
          value: previousConversationEncoded,
        );
      }
      await _installer.uninstall(manifest.id, manifest.version);
      rethrow;
    }
  }

  /// Load a plugin interpreter only when the user actually invokes that plugin.
  /// Native JavaScript runtimes are deliberately excluded from app startup:
  /// a plugin's native engine or entrypoint must never take down Michael's
  /// main screen before the user has asked to use the plugin.
  Future<MichaelPluginJsRuntime> _runtimeFor(MichaelManagedPlugin plugin) async {
    if (!plugin.enabled) throw StateError('Plugin is disabled.');
    final pluginId = plugin.manifest.id;
    final loaded = _runtimes[pluginId];
    if (loaded != null) return loaded;
    final pending = _runtimeLoads[pluginId];
    if (pending != null) return pending;

    final future = _createRuntime(plugin);
    _runtimeLoads[pluginId] = future;
    try {
      return await future;
    } finally {
      if (identical(_runtimeLoads[pluginId], future)) {
        _runtimeLoads.remove(pluginId);
      }
    }
  }

  Future<MichaelPluginJsRuntime> _createRuntime(MichaelManagedPlugin plugin) async {
    final runtime = MichaelPluginJsRuntime();
    try {
      await runtime.load(
        manifest: plugin.manifest,
        packageDirectory: plugin.directory,
      );
      await _restorePluginSettings(plugin.manifest, runtime);
      _runtimes[plugin.manifest.id] = runtime;
      return runtime;
    } catch (_) {
      await runtime.dispose();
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
    for (final provider in manifest.modelProviders) {
      final adapterFile = File('${directory.path}/${provider.adapter.entrypoint}');
      if (!await adapterFile.exists()) {
        throw FormatException('Installed model provider adapter is missing: ${provider.adapter.entrypoint}');
      }
    }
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
    // Startup verifies the signed manifest and every file checksum above, but
    // does not create a native JavaScript interpreter or execute plugin code.
    // The interpreter is created on first command/context/home action instead.
    final managed = MichaelManagedPlugin(
      manifest: manifest,
      directory: directory,
      enabled: enabled,
    );
    _syncModelProviders(managed);
    try {
      registry.register(manifest, enabled: enabled);
    } catch (_) {
      modelHub.removePlugin(manifest.id);
      rethrow;
    }
    _installed[manifest.id] = managed;
  }

  Future<String> executeCommand({
    required String pluginId,
    required String commandId,
    String? voiceDiagnostic,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) {
      return 'این افزونه نصب یا فعال نیست.';
    }
    try {
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeCommand(
        commandId,
        <String, dynamic>{
          'source': 'michael.voice',
          'locale': 'fa-IR',
          if (plugin.manifest.permissions.contains('storage.localKnowledge'))
            'approvedKnowledge': (await _readPluginKnowledge(pluginId)).take(80).toList(),
          if (voiceDiagnostic != null) 'voiceDiagnostic': voiceDiagnostic,
        },
        settings: await _pluginSettings(pluginId),
      );
      await _persistConversationResult(pluginId, result);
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
        finalResult = runtime.invokeHardwareResult(
              hardwareResults,
              context: <String, dynamic>{'stage': 'analysis', 'commandId': commandId},
            ) ??
            result;

        // A hardware-result callback may request one narrowly scoped follow-up
        // motion action. This enables perception -> steering without allowing
        // recursive plugin-controlled hardware chains.
        final followUpRequests = finalResult?['hardwareRequests'];
        if (followUpRequests != null) {
          if (followUpRequests is! List || followUpRequests.length > 1) {
            return 'افزونه بیش از یک فرمان حرکتی پیگیری درخواست کرد؛ میزبان آن را رد کرد.';
          }
          if (followUpRequests.isNotEmpty) {
            final request = followUpRequests.single;
            if (request is! Map<String, dynamic> ||
                request['capability'] != 'robot.motion.request' ||
                !const {'drive', 'stop'}.contains(request['operation'])) {
              return 'مرحله پیگیری فقط یک فرمان محدود حرکت یا توقف را می‌پذیرد.';
            }
            if (request['operation'] == 'drive') {
              final args = request['arguments'];
              final left = args is Map<String, dynamic> ? args['left'] : null;
              final right = args is Map<String, dynamic> ? args['right'] : null;
              if (left is! int || right is! int ||
                  left < -15 || left > 15 || right < -15 || right > 15) {
                return 'سرعت فرمان پیگیری باید عدد صحیحی بین ۱۵- تا ۱۵+ باشد.';
              }
            }
            final followUpResults = await host.executeRequests(
              manifest: plugin.manifest,
              requests: followUpRequests,
            );
            finalResult = runtime.invokeHardwareResult(
                  followUpResults,
                  context: <String, dynamic>{'stage': 'motion', 'commandId': commandId},
                ) ??
                finalResult;
            if (finalResult?['hardwareRequests'] != null) {
              return 'زنجیره فرمان سخت‌افزاری بیش از حد مجاز بود و متوقف شد.';
            }
          }
        }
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

  /// Runs a declared home-card action inside the owning plugin and returns
  /// its text to the existing main conversation. No plugin-specific logic lives
  /// in the host UI.
  Future<String?> activateHomeContribution({
    required String pluginId,
    required String contributionId,
    String? actionId,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) return null;
    final matches = plugin.manifest.homeContributions
        .where((item) => item.id == contributionId)
        .toList(growable: false);
    if (matches.length != 1) return null;
    if (!plugin.manifest.permissions.contains('home.registerWidget')) {
      return 'افزونه مجوز home.registerWidget را اعلام نکرده است.';
    }
    final contribution = matches.single;
    final selectedAction = actionId ?? contribution.id;
    if (selectedAction != contribution.id &&
        !contribution.components.any((component) =>
            component.type == 'button' && component.actionId == selectedAction)) {
      return 'این فرمان در رابط امضاشده افزونه تعریف نشده است.';
    }
    try {
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeHomeAction(
        contributionId: contribution.id,
        source: contribution.source,
        actionId: selectedAction,
        settings: await _pluginSettings(plugin.manifest.id),
      );
      final message = result?['message'];
      if (message is! String || message.trim().isEmpty) {
        return 'ابزار ${contribution.title} پاسخ متنی معتبری نداد.';
      }
      final safe = message.trim();
      return safe.length > 4000 ? safe.substring(0, 4000) : safe;
    } catch (error) {
      return 'اجرای ابزار ${contribution.title} ناموفق بود؛ مکالمه اصلی فعال می‌ماند. (${error.runtimeType})';
    }
  }

  /// Returns the effective settings for all enabled plugins. Stored values
  /// are JSON-validated again against the signed manifest on every read.
  Future<Map<String, Object?>> loadPluginSettings() async {
    _ensureInitialized();
    final values = <String, Object?>{};
    for (final plugin in _installed.values) {
      if (!plugin.enabled) continue;
      for (final setting in plugin.manifest.settingsContributions) {
        final key = _settingStorageKey(plugin.manifest.id, setting.id);
        final encoded = await _secureStorage.read(key: key);
        Object? value = setting.defaultValue;
        if (encoded != null) {
          try {
            final decoded = jsonDecode(encoded);
            if (_isValidSettingValue(setting, decoded)) {
              value = decoded;
            } else {
              await _secureStorage.delete(key: key);
            }
          } catch (_) {
            await _secureStorage.delete(key: key);
          }
        }
        values['${plugin.manifest.id}::${setting.id}'] = value;
      }
    }
    return Map.unmodifiable(values);
  }

  /// Validates, asks the owning plugin to accept, then securely persists a
  /// settings change. Plugin code never receives storage access.
  Future<String> updatePluginSetting({
    required String pluginId,
    required String settingId,
    required Object value,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) {
      throw StateError('افزونه برای تغییر تنظیمات فعال نیست.');
    }
    if (!plugin.manifest.permissions.contains('settings.registerField')) {
      throw StateError('افزونه مجوز ثبت تنظیمات را اعلام نکرده است.');
    }
    final matches = plugin.manifest.settingsContributions
        .where((item) => item.id == settingId)
        .toList(growable: false);
    if (matches.length != 1) {
      throw StateError('شناسه تنظیمات در manifest افزونه پیدا نشد یا تکراری است.');
    }
    final setting = matches.single;
    if (!_isValidSettingValue(setting, value)) {
      throw FormatException('مقدار تنظیم «${setting.label}» با نوع یا گزینه‌های مجاز سازگار نیست.');
    }
    final runtime = await _runtimeFor(plugin);
    final currentSettings = await _pluginSettings(pluginId);
    currentSettings[settingId] = value;
    final result = runtime.invokeSettingChanged(
      settingId: settingId,
      value: value,
      settings: currentSettings,
    );
    if (result != null && result['accepted'] == false) {
      final reason = result['message'];
      throw StateError(reason is String && reason.isNotEmpty
          ? (reason.length > 500 ? reason.substring(0, 500) : reason)
          : 'افزونه این تغییر را نپذیرفت.');
    }
    final effectiveValue = result != null && result.containsKey('value')
        ? result['value']
        : value;
    if (!_isValidSettingValue(setting, effectiveValue)) {
      throw const FormatException('افزونه مقدار تنظیم نامعتبر برگرداند؛ تغییر ذخیره نشد.');
    }
    final encoded = jsonEncode(effectiveValue);
    if (utf8.encode(encoded).length > 2048) {
      throw const FormatException('مقدار تنظیم بیش از حد مجاز است.');
    }
    await _secureStorage.write(
      key: _settingStorageKey(pluginId, settingId),
      value: encoded,
    );
    final message = result?['message'];
    return message is String && message.trim().isNotEmpty
        ? (message.trim().length > 500 ? message.trim().substring(0, 500) : message.trim())
        : 'تنظیم «${setting.label}» ذخیره شد.';
  }

  Future<void> _migratePluginStateForUpgrade({
    required MichaelPluginManifest manifest,
    required MichaelPluginJsRuntime runtime,
    required String fromVersion,
    required Map<String, dynamic> oldSettings,
    Map<String, dynamic>? oldConversationState,
  }) async {
    final result = runtime.invokeUpgrade(
      fromVersion: fromVersion,
      toVersion: manifest.version,
      settings: oldSettings,
      conversationState: oldConversationState,
    );
    final declaredSettings = <String, MichaelPluginSettingContribution>{
      for (final setting in manifest.settingsContributions) setting.id: setting,
    };
    // Stable setting IDs are retained automatically. Removed settings are
    // dropped unless the new plugin explicitly returns a migration snapshot.
    final migratedSettings = <String, dynamic>{
      for (final entry in oldSettings.entries)
        if (declaredSettings.containsKey(entry.key)) entry.key: entry.value,
    };
    if (result != null && result.containsKey('settings')) {
      final rawSettings = result['settings'];
      if (rawSettings is! Map<String, dynamic>) {
        throw const FormatException('Upgrade settings migration must return a JSON object.');
      }
      migratedSettings
        ..clear()
        ..addAll(rawSettings);
    }
    for (final entry in migratedSettings.entries) {
      final setting = declaredSettings[entry.key];
      if (setting == null) {
        throw FormatException('Upgrade returned an undeclared setting: ${entry.key}');
      }
      if (!_isValidSettingValue(setting, entry.value)) {
        throw FormatException('Upgrade returned an invalid value for setting: ${entry.key}');
      }
    }

    // Remove retired setting IDs and persist only values declared by the new
    // signed manifest. Stable IDs retain their values automatically.
    final oldStored = await _secureStorage.readAll();
    final prefix = 'michael.plugin.setting.${manifest.id}.';
    for (final key in oldStored.keys) {
      if (key.startsWith(prefix)) await _secureStorage.delete(key: key);
    }
    for (final setting in manifest.settingsContributions) {
      final value = migratedSettings[setting.id];
      if (value == null) continue;
      await _secureStorage.write(
        key: _settingStorageKey(manifest.id, setting.id),
        value: jsonEncode(value),
      );
    }

    if (result != null && result.containsKey('conversationState')) {
      if (oldConversationState == null) {
        throw const FormatException('Upgrade cannot create or replace a conversation that was not active for this plugin.');
      }
      final rawState = result['conversationState'];
      if (rawState == null) {
        await _secureStorage.delete(key: _conversationStorageKey);
      } else {
        if (rawState is! Map<String, dynamic>) {
          throw const FormatException('Upgrade conversationState must be a JSON object or null.');
        }
        final encoded = jsonEncode({'pluginId': manifest.id, 'state': rawState});
        if (utf8.encode(encoded).length > 16 * 1024) {
          throw const FormatException('Migrated plugin conversation state exceeds 16 KB.');
        }
        await _secureStorage.write(key: _conversationStorageKey, value: encoded);
      }
    }
  }

  Future<Map<String, dynamic>> _pluginSettings(String pluginId) async {
    final all = await loadPluginSettings();
    final prefix = '$pluginId::';
    return <String, dynamic>{
      for (final entry in all.entries)
        if (entry.key.startsWith(prefix))
          entry.key.substring(prefix.length): entry.value,
    };
  }

  bool _isValidSettingValue(
    MichaelPluginSettingContribution setting,
    Object? value,
  ) => switch (setting.kind) {
        'toggle' => value is bool,
        'text' => value is String && value.length <= 500,
        'number' => value is num && value.isFinite,
        'select' => value is String && setting.options.contains(value),
        _ => false,
      };

  Future<void> _restorePluginSettings(
    MichaelPluginManifest manifest,
    MichaelPluginJsRuntime runtime,
  ) async {
    final settings = <String, dynamic>{};
    final storedKeys = <String, String?>{};
    for (final setting in manifest.settingsContributions) {
      final key = _settingStorageKey(manifest.id, setting.id);
      final encoded = await _secureStorage.read(key: key);
      storedKeys[setting.id] = encoded;
      Object? value = setting.defaultValue;
      if (encoded != null) {
        try {
          final decoded = jsonDecode(encoded);
          if (_isValidSettingValue(setting, decoded)) {
            value = decoded;
          } else {
            await _secureStorage.delete(key: key);
            storedKeys[setting.id] = null;
          }
        } catch (_) {
          await _secureStorage.delete(key: key);
          storedKeys[setting.id] = null;
        }
      }
      if (value != null) settings[setting.id] = value;
    }

    // Restore a complete settings snapshot so dependent plugin settings are
    // deterministic regardless of the order in which fields were declared.
    for (final setting in manifest.settingsContributions) {
      final value = settings[setting.id];
      if (value == null) continue;
      final result = runtime.invokeSettingChanged(
        settingId: setting.id,
        value: value as Object,
        settings: settings,
      );
      if (result != null && result['accepted'] == false &&
          storedKeys[setting.id] != null) {
        final key = _settingStorageKey(manifest.id, setting.id);
        await _secureStorage.delete(key: key);
        final fallback = setting.defaultValue;
        if (fallback == null) {
          settings.remove(setting.id);
        } else {
          settings[setting.id] = fallback;
          runtime.invokeSettingChanged(
            settingId: setting.id,
            value: fallback,
            settings: settings,
          );
        }
      }
    }
  }

  String _settingStorageKey(String pluginId, String settingId) =>
      'michael.plugin.setting.$pluginId.$settingId';

  String _pluginKnowledgeFilePath(String pluginId) {
    final safeId = sha256.convert(utf8.encode(pluginId)).toString();
    return '${_root.path}/plugin-data/$safeId/knowledge.json';
  }

  Future<List<Map<String, dynamic>>> _readPluginKnowledge(
    String pluginId,
  ) async {
    final file = File(_pluginKnowledgeFilePath(pluginId));
    if (!await file.exists()) return <Map<String, dynamic>>[];
    final bytes = await file.readAsBytes();
    if (bytes.length > 5 * 1024 * 1024) {
      throw const FormatException('Local plugin knowledge database exceeds 5 MB.');
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic> ||
        decoded['schemaVersion'] != 1 ||
        decoded['records'] is! List) {
      throw const FormatException('Local plugin knowledge database is invalid.');
    }
    return (decoded['records'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .take(10000)
        .toList(growable: true);
  }

  /// Applies a narrowly-scoped, permission-gated local knowledge write.
  /// Plugins cannot choose paths, access other plugins' data, or write files.
  Future<void> _applyPluginStorageRequests(
    MichaelManagedPlugin plugin,
    dynamic rawRequests,
  ) async {
    if (rawRequests == null) return;
    if (!plugin.manifest.permissions.contains('storage.localKnowledge')) {
      throw StateError('Plugin did not declare storage.localKnowledge permission.');
    }
    if (rawRequests is! List || rawRequests.length > 4) {
      throw const FormatException('Plugin local storage requests are invalid.');
    }
    final records = await _readPluginKnowledge(plugin.manifest.id);
    for (final raw in rawRequests) {
      if (raw is! Map<String, dynamic> ||
          raw['operation'] != 'upsert' ||
          raw['collection'] != 'balochi-knowledge' ||
          raw['record'] is! Map<String, dynamic>) {
        throw const FormatException('Unsupported local knowledge operation.');
      }
      final input = Map<String, dynamic>.from(raw['record'] as Map);
      final word = input['word'];
      final meaning = input['meaning'];
      final pronunciation = input['pronunciation'];
      if (word is! String || word.trim().isEmpty || word.length > 200 ||
          meaning is! String || meaning.trim().isEmpty || meaning.length > 1000 ||
          (pronunciation != null &&
              (pronunciation is! String || pronunciation.length > 300))) {
        throw const FormatException('Approved Balochi entry has invalid fields.');
      }
      final normalized = '${word.trim().toLowerCase()}\n${meaning.trim().toLowerCase()}';
      final id = sha256.convert(utf8.encode(normalized)).toString();
      final record = <String, dynamic>{
        'id': id,
        'word': word.trim(),
        'meaning': meaning.trim(),
        if (pronunciation is String && pronunciation.trim().isNotEmpty)
          'pronunciation': pronunciation.trim(),
        'variant': 'مکرانی',
        'status': 'approved',
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
      final index = records.indexWhere((item) => item['id'] == id);
      if (index >= 0) {
        records[index] = record;
      } else {
        if (records.length >= 10000) {
          throw const StateError('Local Balochi knowledge database is full.');
        }
        records.add(record);
      }
    }
    final file = File(_pluginKnowledgeFilePath(plugin.manifest.id));
    await file.parent.create(recursive: true);
    final encoded = jsonEncode({'schemaVersion': 1, 'records': records});
    final bytes = utf8.encode(encoded);
    if (bytes.length > 5 * 1024 * 1024) {
      throw const FormatException('Local plugin knowledge database exceeds 5 MB.');
    }
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  /// Collects bounded domain knowledge from enabled plugins for the main AI.
  Future<String> buildContextForMessage(String message) async {
    _ensureInitialized();
    final contributions = <String>[];
    var remaining = 8000;
    final normalized = message.toLowerCase();
    for (final plugin in _installed.values) {
      if (!plugin.enabled || plugin.manifest.contextContributions.isEmpty) continue;
      final relevant = plugin.manifest.contextContributions.any((item) => item.topics.any((topic) => normalized.contains(topic.toLowerCase())));
      try {
        final knowledge = await _readPluginKnowledge(plugin.manifest.id);
        // Prefer matching entries even beyond the first context window.
        final matches = knowledge.where((record) {
          final word = record['word'];
          return word is String && word.trim().length >= 2 &&
              normalized.contains(word.trim().toLowerCase());
        }).toList(growable: false);
        if (!relevant && matches.isEmpty) continue;
        final matchingIds = matches.map((record) => record['id']).toSet();
        final ordered = <Map<String, dynamic>>[
          ...matches,
          ...knowledge.where((record) => !matchingIds.contains(record['id'])),
        ];
        final runtime = await _runtimeFor(plugin);
        final result = runtime.invokeContext(message, knowledgeRecords: ordered);
        final context = result?['context'];
        if (context is! String || context.trim().isEmpty) continue;
        final safe = context.trim();
        final item = '- ${plugin.manifest.name}: ${safe.length > 4000 ? safe.substring(0, 4000) : safe}';
        if (item.length > remaining) break;
        contributions.add(item);
        remaining -= item.length;
      } catch (_) { continue; }
    }
    return contributions.join('\n');
  }

  Future<void> _persistConversationResult(String pluginId, Map<String, dynamic>? result) async {
    if (result == null || !result.containsKey('conversation')) return;
    final raw = result['conversation'];
    if (raw is! Map<String, dynamic>) throw const FormatException('Plugin conversation response must be an object.');
    if (raw['active'] != true) { await _secureStorage.delete(key: _conversationStorageKey); return; }
    final state = raw['state'];
    if (state is! Map<String, dynamic>) throw const FormatException('Active plugin conversation requires an object state.');
    final encoded = jsonEncode({'pluginId': pluginId, 'state': state});
    if (utf8.encode(encoded).length > 16 * 1024) throw const FormatException('Plugin conversation state exceeds 16 KB.');
    await _secureStorage.write(key: _conversationStorageKey, value: encoded);
  }

  /// Routes the next message in the main chat to the plugin that owns the active conversation.
  Future<String?> handleConversationMessage(String message) async {
    _ensureInitialized();
    final encoded = await _secureStorage.read(key: _conversationStorageKey);
    if (encoded == null) return null;
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic> || decoded['pluginId'] is! String || decoded['state'] is! Map<String, dynamic>) {
        await _secureStorage.delete(key: _conversationStorageKey); return null;
      }
      final pluginId = decoded['pluginId'] as String;
      final plugin = _installed[pluginId];
      if (plugin == null || !plugin.enabled) {
        await _secureStorage.delete(key: _conversationStorageKey); return null;
      }
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeConversationMessage(
        message,
        Map<String, dynamic>.from(decoded['state'] as Map),
        settings: await _pluginSettings(pluginId),
      );
      if (result == null) return null;
      var finalResult = result;
      await _applyPluginStorageRequests(plugin, result['storageRequests']);
      final rawRequests = result['hardwareRequests'];
      if (rawRequests != null) {
        if (rawRequests is! List) throw const FormatException('Plugin conversation hardware requests must be a list.');
        final host = hardwareHost;
        if (host == null) throw StateError('Plugin hardware host is unavailable.');
        final hardwareResults = await host.executeRequests(manifest: plugin.manifest, requests: rawRequests);
        final conversation = result['conversation'];
        final conversationState = conversation is Map<String, dynamic>
            ? conversation['state']
            : null;
        final callbackContext = conversationState is Map<String, dynamic>
            ? <String, dynamic>{
                'workflowStage': conversationState['stage'],
                'setup': conversationState['setup'],
              }
            : const <String, dynamic>{};
        finalResult = runtime.invokeHardwareResult(
          hardwareResults,
          context: callbackContext,
        ) ?? result;
      }
      await _persistConversationResult(pluginId, finalResult);
      final response = finalResult['message'] ?? result['message'];
      if (response is! String || response.trim().isEmpty) return 'افزونه ${plugin.manifest.name} پیام را دریافت کرد، اما پاسخ مکالمه‌ای معتبر نداد.';
      final safe = response.trim(); return safe.length > 4000 ? safe.substring(0, 4000) : safe;
    } catch (error) {
      await _secureStorage.delete(key: _conversationStorageKey);
      return 'ادامه مکالمه افزونه با خطا متوقف شد؛ گفتگوی اصلی مایکل فعال است. (${error.runtimeType})';
    }
  }

  Future<void> setEnabled(String pluginId, bool enabled) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null) throw StateError('افزونه نصب نشده است.');
    final storageKey = _enabledStorageId(pluginId);
    final previousStored = await _secureStorage.read(key: storageKey);
    final previousRuntime = _runtimes[pluginId];
    try {
      // Enabling is metadata-only. The native JavaScript runtime is loaded
      // only when a command or contribution is first invoked.
      // Persist first. If storage fails, the in-memory registry/runtime remain
      // unchanged and the caller can safely retry.
      await _secureStorage.write(
        key: storageKey,
        value: enabled ? 'true' : 'false',
      );
      registry.setEnabled(pluginId, enabled);

      if (!enabled) {
        final activeConversation = await _secureStorage.read(key: _conversationStorageKey);
        if (activeConversation != null && activeConversation.contains('"pluginId":"$pluginId"')) {
          await _secureStorage.delete(key: _conversationStorageKey);
        }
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

      final updatedPlugin = MichaelManagedPlugin(
        manifest: plugin.manifest,
        directory: plugin.directory,
        enabled: enabled,
      );
      _installed[pluginId] = updatedPlugin;
      _syncModelProviders(updatedPlugin);
    } catch (_) {
      // Restore persisted state if the registry/runtime transition failed.
      if (previousStored == null) {
        await _secureStorage.delete(key: storageKey);
      } else {
        await _secureStorage.write(key: storageKey, value: previousStored);
      }
      registry.setEnabled(pluginId, plugin.enabled);
      _syncModelProviders(plugin);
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
    final activeConversation = await _secureStorage.read(key: _conversationStorageKey);
    if (activeConversation != null && activeConversation.contains('"pluginId":"$pluginId"')) {
      await _secureStorage.delete(key: _conversationStorageKey);
    }
    final pendingRuntime = _runtimeLoads.remove(pluginId);
    if (pendingRuntime != null) {
      try { await pendingRuntime; } catch (_) { /* failed lazy load is already isolated */ }
    }
    await _runtimes.remove(pluginId)?.dispose();
    registry.unregister(pluginId);
    final pluginDirectory = Directory('${_root.path}/plugins/$pluginId');
    if (await pluginDirectory.exists()) {
      // Remove every retained version, including rollback packages, so an
      // uninstall cannot silently resurrect an older release at next startup.
      await pluginDirectory.delete(recursive: true);
    }
    _installed.remove(pluginId);
    modelHub.removePlugin(pluginId);
    await _secureStorage.delete(key: _enabledStorageId(pluginId));
    final storedValues = await _secureStorage.readAll();
    final settingPrefix = 'michael.plugin.setting.$pluginId.';
    for (final key in storedValues.keys) {
      if (key.startsWith(settingPrefix) ||
          key == 'michael.plugin.settings.$pluginId') {
        await _secureStorage.delete(key: key);
      }
    }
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
    final pending = _runtimeLoads.values.toList(growable: false);
    _runtimeLoads.clear();
    for (final load in pending) {
      try { await load; } catch (_) { /* startup/chat teardown must continue */ }
    }
    for (final runtime in _runtimes.values) {
      await runtime.dispose();
    }
    _runtimes.clear();
    await modelHub.dispose();
  }
}
).hasMatch(task));

  Future<void> selectTrainingModel({
    required String task,
    required String providerId,
    required String modelId,
  }) async {
    _ensureInitialized();
    if (!_isTrainingTask(task)) {
      throw ArgumentError.value(task, 'task');
    }
    final matches = modelHub.providers.where((p) =>
      p.id == providerId && p.role == 'training' && p.selectable &&
      p.contribution.tasks.contains(task) &&
      p.contribution.runtime.execution == 'on-device' &&
      p.contribution.modelIds.contains(modelId) &&
      modelExecutionBridge.canExecute(p.contribution)).toList();
    if (matches.length != 1) {
      throw StateError('موتور محلی آموزش آماده اجرا نیست.');
    }
    await _secureStorage.write(
      key: 'michael.training.task.$task',
      value: jsonEncode({'providerId': providerId, 'modelId': modelId}),
    );
  }

  Stream<String> streamTrainingTask({
    required String task,
    required String prompt,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async* {
    _ensureInitialized();
    if (!_isTrainingTask(task)) {
      throw ArgumentError.value(task, 'task');
    }

    // A user-pinned task choice wins. Otherwise select the highest-priority
    // ready, enabled, on-device provider that explicitly supports this task.
    final saved = await _secureStorage.read(key: 'michael.training.task.$task');
    String? providerId;
    String? modelId;
    if (saved != null) {
      final selection = jsonDecode(saved);
      if (selection is! Map<String, dynamic> ||
          selection['providerId'] is! String ||
          selection['modelId'] is! String) {
        throw const FormatException('انتخاب موتور آموزش معتبر نیست.');
      }
      providerId = selection['providerId'] as String;
      modelId = selection['modelId'] as String;
    } else {
      final candidates = modelHub.providers.where((p) =>
        p.role == 'training' && p.selectable &&
        p.contribution.tasks.contains(task) &&
        p.contribution.runtime.execution == 'on-device' &&
        p.contribution.modelIds.isNotEmpty &&
        modelExecutionBridge.canExecute(p.contribution)).toList()
        ..sort((a, b) => a.contribution.priority.compareTo(b.contribution.priority));
      if (candidates.isEmpty) {
        throw StateError('برای این وظیفه هیچ موتور محلیِ آماده و سازگاری پیدا نشد.');
      }
      providerId = candidates.first.id;
      modelId = candidates.first.contribution.modelIds.first;
    }

    final resolvedProviderId = providerId;
    final resolvedModelId = modelId;
    if (resolvedProviderId == null || resolvedModelId == null) {
      throw StateError('انتخاب موتور محلی برای این وظیفه کامل نیست.');
    }
    final matches = modelHub.providers.where((p) =>
      p.id == resolvedProviderId && p.role == 'training' && p.selectable &&
      p.contribution.tasks.contains(task) &&
      p.contribution.runtime.execution == 'on-device' &&
      p.contribution.modelIds.contains(resolvedModelId) &&
      modelExecutionBridge.canExecute(p.contribution)).toList();
    if (matches.length != 1) {
      throw StateError('موتور محلی انتخاب‌شده برای این وظیفه دیگر آماده یا سازگار نیست.');
    }
    yield* streamModelCompletion(
      providerId: resolvedProviderId,
      modelId: resolvedModelId,
      prompt: '[task:$task] $prompt',
      history: history,
    );
  }

  /// Uses the stable role selection stored by the host.
  Stream<String> streamSelectedModelCompletion({
    required String role,
    required String prompt,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async* {
    final providerId = await loadModelSelection(role);
    if (providerId == null) {
      throw StateError('برای این نقش هنوز موتوری انتخاب نشده است.');
    }
    final provider = modelHub.providers
        .where((item) => item.id == providerId && item.role == role)
        .toList(growable: false);
    if (provider.length != 1 || provider.single.contribution.modelIds.isEmpty) {
      throw StateError('موتور ذخیره‌شده دیگر در دسترس نیست.');
    }
    yield* streamModelCompletion(
      providerId: providerId,
      modelId: provider.single.contribution.modelIds.first,
      prompt: prompt,
      history: history,
    );
  }

  void updateModelProviderReadiness(
    String providerId,
    MichaelModelProviderState state, {
    String? unavailableReason,
  }) {
    _ensureInitialized();
    modelHub.setProviderState(
      providerId,
      state,
      unavailableReason: unavailableReason,
    );
  }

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
          } catch (error) {
            // Platform-channel failures are not evidence of a corrupt plugin.
            // Propagate them so startup remains retryable instead of silently
            // marking every installed package as invalid.
            if (error is PlatformException || error is MissingPluginException) {
              rethrow;
            }
            // Keep genuinely invalid versions for recovery, but never register
            // or execute them.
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
    final manifest = MichaelPluginManifest.fromJson(decoded);
    for (final provider in manifest.modelProviders) {
      final adapterExists = archive.files.any((file) =>
          file.isFile && file.name == provider.adapter.entrypoint);
      if (!adapterExists) {
        throw FormatException('Model provider adapter file is missing: ${provider.adapter.entrypoint}');
      }
    }
    return manifest;
  }

  Future<MichaelManagedPlugin> installPackage(
    Uint8List packageBytes, {
    String? publisherPublicKeyBase64,
  }) async {
    _ensureInitialized();
    final manifest = inspectPackage(packageBytes);
    final previous = _installed[manifest.id];
    final previousSettings = previous == null
        ? <String, dynamic>{}
        : await _pluginSettings(manifest.id);
    final previousConversationEncoded =
        await _secureStorage.read(key: _conversationStorageKey);
    Map<String, dynamic>? previousConversationState;
    if (previousConversationEncoded != null) {
      try {
        final decoded = jsonDecode(previousConversationEncoded);
        if (decoded is Map<String, dynamic> &&
            decoded['pluginId'] == manifest.id &&
            decoded['state'] is Map<String, dynamic>) {
          previousConversationState =
              Map<String, dynamic>.from(decoded['state'] as Map);
        }
      } catch (_) {
        // Invalid stale state is not passed into an upgrade callback.
      }
    }
    final allSecureValuesBeforeUpgrade = await _secureStorage.readAll();
    final previousSettingStorage = <String, String>{};
    final previousSettingPrefix = 'michael.plugin.setting.${manifest.id}.';
    for (final entry in allSecureValuesBeforeUpgrade.entries) {
      if (entry.key.startsWith(previousSettingPrefix)) {
        previousSettingStorage[entry.key] = entry.value;
      }
    }
    final publisherStorageKey = _publisherKeyStorageId(
      manifest.publisherId,
      manifest.publisherKeyId,
    );
    final pinnedPublisherKey = await _secureStorage.read(key: publisherStorageKey);
    final suppliedKey = publisherPublicKeyBase64?.trim();
    final trustedKey = suppliedKey != null && suppliedKey.isNotEmpty
        ? suppliedKey
        : pinnedPublisherKey;
    if (trustedKey == null || trustedKey.isEmpty) {
      throw const FormatException('برای اولین نصب این ناشر، کلید عمومی معتبر لازم است.');
    }
    final keyBytes = _decodePublisherKey(trustedKey);
    if (keyBytes.length != 32) {
      throw const FormatException('کلید عمومی Ed25519 باید دقیقاً ۳۲ بایت باشد.');
    }
    final publicKey = SimplePublicKey(keyBytes, type: KeyPairType.ed25519);
    final algorithm = Ed25519();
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

    final wasEnabled = previous?.enabled ?? true;
    final runtime = wasEnabled ? MichaelPluginJsRuntime() : null;
    final previousRuntime = _runtimes[manifest.id];
    final enabledStorageKey = _enabledStorageId(manifest.id);
    final previousEnabledStorageValue = await _secureStorage.read(key: enabledStorageKey);
    var registrySwitched = false;
    var previousUnregistered = false;
    try {
      if (runtime != null) {
        await runtime.load(
          manifest: installed.manifest,
          packageDirectory: installed.directory,
        );
        if (previous != null) {
          await _migratePluginStateForUpgrade(
            manifest: installed.manifest,
            runtime: runtime,
            fromVersion: previous.manifest.version,
            oldSettings: previousSettings,
            oldConversationState: previousConversationState,
          );
        }
        await _restorePluginSettings(installed.manifest, runtime);
      }
      if (previous != null) {
        // Stop old code from holding hardware while the new signed version
        // takes over. A fresh version must request consent again.
        await hardwareHost?.releasePluginResources(manifest.id);
        await hardwareHost?.revokePluginGrants(manifest.id);
        registry.unregister(manifest.id);
        previousUnregistered = true;
      }
      registry.register(installed.manifest, enabled: wasEnabled);
      registrySwitched = true;
      if (runtime == null) {
        _runtimes.remove(manifest.id);
      } else {
        _runtimes[manifest.id] = runtime;
      }
      final managed = MichaelManagedPlugin(
        manifest: installed.manifest,
        directory: installed.directory,
        enabled: wasEnabled,
      );
      _installed[manifest.id] = managed;
      _syncModelProviders(managed);
      await _secureStorage.write(
        key: enabledStorageKey,
        value: wasEnabled ? 'true' : 'false',
      );
      if (pinnedPublisherKey == null) {
        await _secureStorage.write(
          key: publisherStorageKey,
          value: base64.encode(keyBytes),
        );
      }

      // Keep the previous signed version on disk as a recovery point. The
      // active registry points only at the new version; user settings remain
      // keyed by stable plugin ID and survive this replacement.
      try {
        await previousRuntime?.dispose();
      } catch (_) {
        // A stale interpreter must not roll back an already committed package.
      }
      return managed;
    } catch (_) {
      await runtime?.dispose();
      if (registrySwitched) registry.unregister(manifest.id);
      if (previous != null) {
        if (previousUnregistered || registrySwitched) {
          registry.register(previous.manifest, enabled: previous.enabled);
        }
        _installed[manifest.id] = previous;
        _syncModelProviders(previous);
        if (previousRuntime == null) {
          _runtimes.remove(manifest.id);
        } else {
          _runtimes[manifest.id] = previousRuntime;
        }
      } else {
        _installed.remove(manifest.id);
        modelHub.removePlugin(manifest.id);
        _runtimes.remove(manifest.id);
      }
      if (previousEnabledStorageValue == null) {
        await _secureStorage.delete(key: enabledStorageKey);
      } else {
        await _secureStorage.write(
          key: enabledStorageKey,
          value: previousEnabledStorageValue,
        );
      }
      if (pinnedPublisherKey == null) {
        await _secureStorage.delete(key: publisherStorageKey);
      }
      // A rejected migration must leave the old plugin's settings and active
      // conversation exactly as they were before the update attempt.
      final currentSecureValues = await _secureStorage.readAll();
      for (final key in currentSecureValues.keys) {
        if (key.startsWith(previousSettingPrefix) &&
            !previousSettingStorage.containsKey(key)) {
          await _secureStorage.delete(key: key);
        }
      }
      for (final entry in previousSettingStorage.entries) {
        await _secureStorage.write(key: entry.key, value: entry.value);
      }
      if (previousConversationEncoded == null) {
        await _secureStorage.delete(key: _conversationStorageKey);
      } else {
        await _secureStorage.write(
          key: _conversationStorageKey,
          value: previousConversationEncoded,
        );
      }
      await _installer.uninstall(manifest.id, manifest.version);
      rethrow;
    }
  }

  /// Load a plugin interpreter only when the user actually invokes that plugin.
  /// Native JavaScript runtimes are deliberately excluded from app startup:
  /// a plugin's native engine or entrypoint must never take down Michael's
  /// main screen before the user has asked to use the plugin.
  Future<MichaelPluginJsRuntime> _runtimeFor(MichaelManagedPlugin plugin) async {
    if (!plugin.enabled) throw StateError('Plugin is disabled.');
    final pluginId = plugin.manifest.id;
    final loaded = _runtimes[pluginId];
    if (loaded != null) return loaded;
    final pending = _runtimeLoads[pluginId];
    if (pending != null) return pending;

    final future = _createRuntime(plugin);
    _runtimeLoads[pluginId] = future;
    try {
      return await future;
    } finally {
      if (identical(_runtimeLoads[pluginId], future)) {
        _runtimeLoads.remove(pluginId);
      }
    }
  }

  Future<MichaelPluginJsRuntime> _createRuntime(MichaelManagedPlugin plugin) async {
    final runtime = MichaelPluginJsRuntime();
    try {
      await runtime.load(
        manifest: plugin.manifest,
        packageDirectory: plugin.directory,
      );
      await _restorePluginSettings(plugin.manifest, runtime);
      _runtimes[plugin.manifest.id] = runtime;
      return runtime;
    } catch (_) {
      await runtime.dispose();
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
    for (final provider in manifest.modelProviders) {
      final adapterFile = File('${directory.path}/${provider.adapter.entrypoint}');
      if (!await adapterFile.exists()) {
        throw FormatException('Installed model provider adapter is missing: ${provider.adapter.entrypoint}');
      }
    }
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
    // Startup verifies the signed manifest and every file checksum above, but
    // does not create a native JavaScript interpreter or execute plugin code.
    // The interpreter is created on first command/context/home action instead.
    final managed = MichaelManagedPlugin(
      manifest: manifest,
      directory: directory,
      enabled: enabled,
    );
    _syncModelProviders(managed);
    try {
      registry.register(manifest, enabled: enabled);
    } catch (_) {
      modelHub.removePlugin(manifest.id);
      rethrow;
    }
    _installed[manifest.id] = managed;
  }

  Future<String> executeCommand({
    required String pluginId,
    required String commandId,
    String? voiceDiagnostic,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) {
      return 'این افزونه نصب یا فعال نیست.';
    }
    try {
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeCommand(
        commandId,
        <String, dynamic>{
          'source': 'michael.voice',
          'locale': 'fa-IR',
          if (plugin.manifest.permissions.contains('storage.localKnowledge'))
            'approvedKnowledge': (await _readPluginKnowledge(pluginId)).take(80).toList(),
          if (voiceDiagnostic != null) 'voiceDiagnostic': voiceDiagnostic,
        },
        settings: await _pluginSettings(pluginId),
      );
      await _persistConversationResult(pluginId, result);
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
        finalResult = runtime.invokeHardwareResult(
              hardwareResults,
              context: <String, dynamic>{'stage': 'analysis', 'commandId': commandId},
            ) ??
            result;

        // A hardware-result callback may request one narrowly scoped follow-up
        // motion action. This enables perception -> steering without allowing
        // recursive plugin-controlled hardware chains.
        final followUpRequests = finalResult?['hardwareRequests'];
        if (followUpRequests != null) {
          if (followUpRequests is! List || followUpRequests.length > 1) {
            return 'افزونه بیش از یک فرمان حرکتی پیگیری درخواست کرد؛ میزبان آن را رد کرد.';
          }
          if (followUpRequests.isNotEmpty) {
            final request = followUpRequests.single;
            if (request is! Map<String, dynamic> ||
                request['capability'] != 'robot.motion.request' ||
                !const {'drive', 'stop'}.contains(request['operation'])) {
              return 'مرحله پیگیری فقط یک فرمان محدود حرکت یا توقف را می‌پذیرد.';
            }
            if (request['operation'] == 'drive') {
              final args = request['arguments'];
              final left = args is Map<String, dynamic> ? args['left'] : null;
              final right = args is Map<String, dynamic> ? args['right'] : null;
              if (left is! int || right is! int ||
                  left < -15 || left > 15 || right < -15 || right > 15) {
                return 'سرعت فرمان پیگیری باید عدد صحیحی بین ۱۵- تا ۱۵+ باشد.';
              }
            }
            final followUpResults = await host.executeRequests(
              manifest: plugin.manifest,
              requests: followUpRequests,
            );
            finalResult = runtime.invokeHardwareResult(
                  followUpResults,
                  context: <String, dynamic>{'stage': 'motion', 'commandId': commandId},
                ) ??
                finalResult;
            if (finalResult?['hardwareRequests'] != null) {
              return 'زنجیره فرمان سخت‌افزاری بیش از حد مجاز بود و متوقف شد.';
            }
          }
        }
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

  /// Runs a declared home-card action inside the owning plugin and returns
  /// its text to the existing main conversation. No plugin-specific logic lives
  /// in the host UI.
  Future<String?> activateHomeContribution({
    required String pluginId,
    required String contributionId,
    String? actionId,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) return null;
    final matches = plugin.manifest.homeContributions
        .where((item) => item.id == contributionId)
        .toList(growable: false);
    if (matches.length != 1) return null;
    if (!plugin.manifest.permissions.contains('home.registerWidget')) {
      return 'افزونه مجوز home.registerWidget را اعلام نکرده است.';
    }
    final contribution = matches.single;
    final selectedAction = actionId ?? contribution.id;
    if (selectedAction != contribution.id &&
        !contribution.components.any((component) =>
            component.type == 'button' && component.actionId == selectedAction)) {
      return 'این فرمان در رابط امضاشده افزونه تعریف نشده است.';
    }
    try {
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeHomeAction(
        contributionId: contribution.id,
        source: contribution.source,
        actionId: selectedAction,
        settings: await _pluginSettings(plugin.manifest.id),
      );
      final message = result?['message'];
      if (message is! String || message.trim().isEmpty) {
        return 'ابزار ${contribution.title} پاسخ متنی معتبری نداد.';
      }
      final safe = message.trim();
      return safe.length > 4000 ? safe.substring(0, 4000) : safe;
    } catch (error) {
      return 'اجرای ابزار ${contribution.title} ناموفق بود؛ مکالمه اصلی فعال می‌ماند. (${error.runtimeType})';
    }
  }

  /// Returns the effective settings for all enabled plugins. Stored values
  /// are JSON-validated again against the signed manifest on every read.
  Future<Map<String, Object?>> loadPluginSettings() async {
    _ensureInitialized();
    final values = <String, Object?>{};
    for (final plugin in _installed.values) {
      if (!plugin.enabled) continue;
      for (final setting in plugin.manifest.settingsContributions) {
        final key = _settingStorageKey(plugin.manifest.id, setting.id);
        final encoded = await _secureStorage.read(key: key);
        Object? value = setting.defaultValue;
        if (encoded != null) {
          try {
            final decoded = jsonDecode(encoded);
            if (_isValidSettingValue(setting, decoded)) {
              value = decoded;
            } else {
              await _secureStorage.delete(key: key);
            }
          } catch (_) {
            await _secureStorage.delete(key: key);
          }
        }
        values['${plugin.manifest.id}::${setting.id}'] = value;
      }
    }
    return Map.unmodifiable(values);
  }

  /// Validates, asks the owning plugin to accept, then securely persists a
  /// settings change. Plugin code never receives storage access.
  Future<String> updatePluginSetting({
    required String pluginId,
    required String settingId,
    required Object value,
  }) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null || !plugin.enabled) {
      throw StateError('افزونه برای تغییر تنظیمات فعال نیست.');
    }
    if (!plugin.manifest.permissions.contains('settings.registerField')) {
      throw StateError('افزونه مجوز ثبت تنظیمات را اعلام نکرده است.');
    }
    final matches = plugin.manifest.settingsContributions
        .where((item) => item.id == settingId)
        .toList(growable: false);
    if (matches.length != 1) {
      throw StateError('شناسه تنظیمات در manifest افزونه پیدا نشد یا تکراری است.');
    }
    final setting = matches.single;
    if (!_isValidSettingValue(setting, value)) {
      throw FormatException('مقدار تنظیم «${setting.label}» با نوع یا گزینه‌های مجاز سازگار نیست.');
    }
    final runtime = await _runtimeFor(plugin);
    final currentSettings = await _pluginSettings(pluginId);
    currentSettings[settingId] = value;
    final result = runtime.invokeSettingChanged(
      settingId: settingId,
      value: value,
      settings: currentSettings,
    );
    if (result != null && result['accepted'] == false) {
      final reason = result['message'];
      throw StateError(reason is String && reason.isNotEmpty
          ? (reason.length > 500 ? reason.substring(0, 500) : reason)
          : 'افزونه این تغییر را نپذیرفت.');
    }
    final effectiveValue = result != null && result.containsKey('value')
        ? result['value']
        : value;
    if (!_isValidSettingValue(setting, effectiveValue)) {
      throw const FormatException('افزونه مقدار تنظیم نامعتبر برگرداند؛ تغییر ذخیره نشد.');
    }
    final encoded = jsonEncode(effectiveValue);
    if (utf8.encode(encoded).length > 2048) {
      throw const FormatException('مقدار تنظیم بیش از حد مجاز است.');
    }
    await _secureStorage.write(
      key: _settingStorageKey(pluginId, settingId),
      value: encoded,
    );
    final message = result?['message'];
    return message is String && message.trim().isNotEmpty
        ? (message.trim().length > 500 ? message.trim().substring(0, 500) : message.trim())
        : 'تنظیم «${setting.label}» ذخیره شد.';
  }

  Future<void> _migratePluginStateForUpgrade({
    required MichaelPluginManifest manifest,
    required MichaelPluginJsRuntime runtime,
    required String fromVersion,
    required Map<String, dynamic> oldSettings,
    Map<String, dynamic>? oldConversationState,
  }) async {
    final result = runtime.invokeUpgrade(
      fromVersion: fromVersion,
      toVersion: manifest.version,
      settings: oldSettings,
      conversationState: oldConversationState,
    );
    final declaredSettings = <String, MichaelPluginSettingContribution>{
      for (final setting in manifest.settingsContributions) setting.id: setting,
    };
    // Stable setting IDs are retained automatically. Removed settings are
    // dropped unless the new plugin explicitly returns a migration snapshot.
    final migratedSettings = <String, dynamic>{
      for (final entry in oldSettings.entries)
        if (declaredSettings.containsKey(entry.key)) entry.key: entry.value,
    };
    if (result != null && result.containsKey('settings')) {
      final rawSettings = result['settings'];
      if (rawSettings is! Map<String, dynamic>) {
        throw const FormatException('Upgrade settings migration must return a JSON object.');
      }
      migratedSettings
        ..clear()
        ..addAll(rawSettings);
    }
    for (final entry in migratedSettings.entries) {
      final setting = declaredSettings[entry.key];
      if (setting == null) {
        throw FormatException('Upgrade returned an undeclared setting: ${entry.key}');
      }
      if (!_isValidSettingValue(setting, entry.value)) {
        throw FormatException('Upgrade returned an invalid value for setting: ${entry.key}');
      }
    }

    // Remove retired setting IDs and persist only values declared by the new
    // signed manifest. Stable IDs retain their values automatically.
    final oldStored = await _secureStorage.readAll();
    final prefix = 'michael.plugin.setting.${manifest.id}.';
    for (final key in oldStored.keys) {
      if (key.startsWith(prefix)) await _secureStorage.delete(key: key);
    }
    for (final setting in manifest.settingsContributions) {
      final value = migratedSettings[setting.id];
      if (value == null) continue;
      await _secureStorage.write(
        key: _settingStorageKey(manifest.id, setting.id),
        value: jsonEncode(value),
      );
    }

    if (result != null && result.containsKey('conversationState')) {
      if (oldConversationState == null) {
        throw const FormatException('Upgrade cannot create or replace a conversation that was not active for this plugin.');
      }
      final rawState = result['conversationState'];
      if (rawState == null) {
        await _secureStorage.delete(key: _conversationStorageKey);
      } else {
        if (rawState is! Map<String, dynamic>) {
          throw const FormatException('Upgrade conversationState must be a JSON object or null.');
        }
        final encoded = jsonEncode({'pluginId': manifest.id, 'state': rawState});
        if (utf8.encode(encoded).length > 16 * 1024) {
          throw const FormatException('Migrated plugin conversation state exceeds 16 KB.');
        }
        await _secureStorage.write(key: _conversationStorageKey, value: encoded);
      }
    }
  }

  Future<Map<String, dynamic>> _pluginSettings(String pluginId) async {
    final all = await loadPluginSettings();
    final prefix = '$pluginId::';
    return <String, dynamic>{
      for (final entry in all.entries)
        if (entry.key.startsWith(prefix))
          entry.key.substring(prefix.length): entry.value,
    };
  }

  bool _isValidSettingValue(
    MichaelPluginSettingContribution setting,
    Object? value,
  ) => switch (setting.kind) {
        'toggle' => value is bool,
        'text' => value is String && value.length <= 500,
        'number' => value is num && value.isFinite,
        'select' => value is String && setting.options.contains(value),
        _ => false,
      };

  Future<void> _restorePluginSettings(
    MichaelPluginManifest manifest,
    MichaelPluginJsRuntime runtime,
  ) async {
    final settings = <String, dynamic>{};
    final storedKeys = <String, String?>{};
    for (final setting in manifest.settingsContributions) {
      final key = _settingStorageKey(manifest.id, setting.id);
      final encoded = await _secureStorage.read(key: key);
      storedKeys[setting.id] = encoded;
      Object? value = setting.defaultValue;
      if (encoded != null) {
        try {
          final decoded = jsonDecode(encoded);
          if (_isValidSettingValue(setting, decoded)) {
            value = decoded;
          } else {
            await _secureStorage.delete(key: key);
            storedKeys[setting.id] = null;
          }
        } catch (_) {
          await _secureStorage.delete(key: key);
          storedKeys[setting.id] = null;
        }
      }
      if (value != null) settings[setting.id] = value;
    }

    // Restore a complete settings snapshot so dependent plugin settings are
    // deterministic regardless of the order in which fields were declared.
    for (final setting in manifest.settingsContributions) {
      final value = settings[setting.id];
      if (value == null) continue;
      final result = runtime.invokeSettingChanged(
        settingId: setting.id,
        value: value as Object,
        settings: settings,
      );
      if (result != null && result['accepted'] == false &&
          storedKeys[setting.id] != null) {
        final key = _settingStorageKey(manifest.id, setting.id);
        await _secureStorage.delete(key: key);
        final fallback = setting.defaultValue;
        if (fallback == null) {
          settings.remove(setting.id);
        } else {
          settings[setting.id] = fallback;
          runtime.invokeSettingChanged(
            settingId: setting.id,
            value: fallback,
            settings: settings,
          );
        }
      }
    }
  }

  String _settingStorageKey(String pluginId, String settingId) =>
      'michael.plugin.setting.$pluginId.$settingId';

  String _pluginKnowledgeFilePath(String pluginId) {
    final safeId = sha256.convert(utf8.encode(pluginId)).toString();
    return '${_root.path}/plugin-data/$safeId/knowledge.json';
  }

  Future<List<Map<String, dynamic>>> _readPluginKnowledge(
    String pluginId,
  ) async {
    final file = File(_pluginKnowledgeFilePath(pluginId));
    if (!await file.exists()) return <Map<String, dynamic>>[];
    final bytes = await file.readAsBytes();
    if (bytes.length > 5 * 1024 * 1024) {
      throw const FormatException('Local plugin knowledge database exceeds 5 MB.');
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic> ||
        decoded['schemaVersion'] != 1 ||
        decoded['records'] is! List) {
      throw const FormatException('Local plugin knowledge database is invalid.');
    }
    return (decoded['records'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .take(10000)
        .toList(growable: true);
  }

  /// Applies a narrowly-scoped, permission-gated local knowledge write.
  /// Plugins cannot choose paths, access other plugins' data, or write files.
  Future<void> _applyPluginStorageRequests(
    MichaelManagedPlugin plugin,
    dynamic rawRequests,
  ) async {
    if (rawRequests == null) return;
    if (!plugin.manifest.permissions.contains('storage.localKnowledge')) {
      throw StateError('Plugin did not declare storage.localKnowledge permission.');
    }
    if (rawRequests is! List || rawRequests.length > 4) {
      throw const FormatException('Plugin local storage requests are invalid.');
    }
    final records = await _readPluginKnowledge(plugin.manifest.id);
    for (final raw in rawRequests) {
      if (raw is! Map<String, dynamic> ||
          raw['operation'] != 'upsert' ||
          raw['collection'] != 'balochi-knowledge' ||
          raw['record'] is! Map<String, dynamic>) {
        throw const FormatException('Unsupported local knowledge operation.');
      }
      final input = Map<String, dynamic>.from(raw['record'] as Map);
      final word = input['word'];
      final meaning = input['meaning'];
      final pronunciation = input['pronunciation'];
      if (word is! String || word.trim().isEmpty || word.length > 200 ||
          meaning is! String || meaning.trim().isEmpty || meaning.length > 1000 ||
          (pronunciation != null &&
              (pronunciation is! String || pronunciation.length > 300))) {
        throw const FormatException('Approved Balochi entry has invalid fields.');
      }
      final normalized = '${word.trim().toLowerCase()}\n${meaning.trim().toLowerCase()}';
      final id = sha256.convert(utf8.encode(normalized)).toString();
      final record = <String, dynamic>{
        'id': id,
        'word': word.trim(),
        'meaning': meaning.trim(),
        if (pronunciation is String && pronunciation.trim().isNotEmpty)
          'pronunciation': pronunciation.trim(),
        'variant': 'مکرانی',
        'status': 'approved',
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
      final index = records.indexWhere((item) => item['id'] == id);
      if (index >= 0) {
        records[index] = record;
      } else {
        if (records.length >= 10000) {
          throw const StateError('Local Balochi knowledge database is full.');
        }
        records.add(record);
      }
    }
    final file = File(_pluginKnowledgeFilePath(plugin.manifest.id));
    await file.parent.create(recursive: true);
    final encoded = jsonEncode({'schemaVersion': 1, 'records': records});
    final bytes = utf8.encode(encoded);
    if (bytes.length > 5 * 1024 * 1024) {
      throw const FormatException('Local plugin knowledge database exceeds 5 MB.');
    }
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  /// Collects bounded domain knowledge from enabled plugins for the main AI.
  Future<String> buildContextForMessage(String message) async {
    _ensureInitialized();
    final contributions = <String>[];
    var remaining = 8000;
    final normalized = message.toLowerCase();
    for (final plugin in _installed.values) {
      if (!plugin.enabled || plugin.manifest.contextContributions.isEmpty) continue;
      final relevant = plugin.manifest.contextContributions.any((item) => item.topics.any((topic) => normalized.contains(topic.toLowerCase())));
      try {
        final knowledge = await _readPluginKnowledge(plugin.manifest.id);
        // Prefer matching entries even beyond the first context window.
        final matches = knowledge.where((record) {
          final word = record['word'];
          return word is String && word.trim().length >= 2 &&
              normalized.contains(word.trim().toLowerCase());
        }).toList(growable: false);
        if (!relevant && matches.isEmpty) continue;
        final matchingIds = matches.map((record) => record['id']).toSet();
        final ordered = <Map<String, dynamic>>[
          ...matches,
          ...knowledge.where((record) => !matchingIds.contains(record['id'])),
        ];
        final runtime = await _runtimeFor(plugin);
        final result = runtime.invokeContext(message, knowledgeRecords: ordered);
        final context = result?['context'];
        if (context is! String || context.trim().isEmpty) continue;
        final safe = context.trim();
        final item = '- ${plugin.manifest.name}: ${safe.length > 4000 ? safe.substring(0, 4000) : safe}';
        if (item.length > remaining) break;
        contributions.add(item);
        remaining -= item.length;
      } catch (_) { continue; }
    }
    return contributions.join('\n');
  }

  Future<void> _persistConversationResult(String pluginId, Map<String, dynamic>? result) async {
    if (result == null || !result.containsKey('conversation')) return;
    final raw = result['conversation'];
    if (raw is! Map<String, dynamic>) throw const FormatException('Plugin conversation response must be an object.');
    if (raw['active'] != true) { await _secureStorage.delete(key: _conversationStorageKey); return; }
    final state = raw['state'];
    if (state is! Map<String, dynamic>) throw const FormatException('Active plugin conversation requires an object state.');
    final encoded = jsonEncode({'pluginId': pluginId, 'state': state});
    if (utf8.encode(encoded).length > 16 * 1024) throw const FormatException('Plugin conversation state exceeds 16 KB.');
    await _secureStorage.write(key: _conversationStorageKey, value: encoded);
  }

  /// Routes the next message in the main chat to the plugin that owns the active conversation.
  Future<String?> handleConversationMessage(String message) async {
    _ensureInitialized();
    final encoded = await _secureStorage.read(key: _conversationStorageKey);
    if (encoded == null) return null;
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic> || decoded['pluginId'] is! String || decoded['state'] is! Map<String, dynamic>) {
        await _secureStorage.delete(key: _conversationStorageKey); return null;
      }
      final pluginId = decoded['pluginId'] as String;
      final plugin = _installed[pluginId];
      if (plugin == null || !plugin.enabled) {
        await _secureStorage.delete(key: _conversationStorageKey); return null;
      }
      final runtime = await _runtimeFor(plugin);
      final result = runtime.invokeConversationMessage(
        message,
        Map<String, dynamic>.from(decoded['state'] as Map),
        settings: await _pluginSettings(pluginId),
      );
      if (result == null) return null;
      var finalResult = result;
      await _applyPluginStorageRequests(plugin, result['storageRequests']);
      final rawRequests = result['hardwareRequests'];
      if (rawRequests != null) {
        if (rawRequests is! List) throw const FormatException('Plugin conversation hardware requests must be a list.');
        final host = hardwareHost;
        if (host == null) throw StateError('Plugin hardware host is unavailable.');
        final hardwareResults = await host.executeRequests(manifest: plugin.manifest, requests: rawRequests);
        final conversation = result['conversation'];
        final conversationState = conversation is Map<String, dynamic>
            ? conversation['state']
            : null;
        final callbackContext = conversationState is Map<String, dynamic>
            ? <String, dynamic>{
                'workflowStage': conversationState['stage'],
                'setup': conversationState['setup'],
              }
            : const <String, dynamic>{};
        finalResult = runtime.invokeHardwareResult(
          hardwareResults,
          context: callbackContext,
        ) ?? result;
      }
      await _persistConversationResult(pluginId, finalResult);
      final response = finalResult['message'] ?? result['message'];
      if (response is! String || response.trim().isEmpty) return 'افزونه ${plugin.manifest.name} پیام را دریافت کرد، اما پاسخ مکالمه‌ای معتبر نداد.';
      final safe = response.trim(); return safe.length > 4000 ? safe.substring(0, 4000) : safe;
    } catch (error) {
      await _secureStorage.delete(key: _conversationStorageKey);
      return 'ادامه مکالمه افزونه با خطا متوقف شد؛ گفتگوی اصلی مایکل فعال است. (${error.runtimeType})';
    }
  }

  Future<void> setEnabled(String pluginId, bool enabled) async {
    _ensureInitialized();
    final plugin = _installed[pluginId];
    if (plugin == null) throw StateError('افزونه نصب نشده است.');
    final storageKey = _enabledStorageId(pluginId);
    final previousStored = await _secureStorage.read(key: storageKey);
    final previousRuntime = _runtimes[pluginId];
    try {
      // Enabling is metadata-only. The native JavaScript runtime is loaded
      // only when a command or contribution is first invoked.
      // Persist first. If storage fails, the in-memory registry/runtime remain
      // unchanged and the caller can safely retry.
      await _secureStorage.write(
        key: storageKey,
        value: enabled ? 'true' : 'false',
      );
      registry.setEnabled(pluginId, enabled);

      if (!enabled) {
        final activeConversation = await _secureStorage.read(key: _conversationStorageKey);
        if (activeConversation != null && activeConversation.contains('"pluginId":"$pluginId"')) {
          await _secureStorage.delete(key: _conversationStorageKey);
        }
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

      final updatedPlugin = MichaelManagedPlugin(
        manifest: plugin.manifest,
        directory: plugin.directory,
        enabled: enabled,
      );
      _installed[pluginId] = updatedPlugin;
      _syncModelProviders(updatedPlugin);
    } catch (_) {
      // Restore persisted state if the registry/runtime transition failed.
      if (previousStored == null) {
        await _secureStorage.delete(key: storageKey);
      } else {
        await _secureStorage.write(key: storageKey, value: previousStored);
      }
      registry.setEnabled(pluginId, plugin.enabled);
      _syncModelProviders(plugin);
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
    final activeConversation = await _secureStorage.read(key: _conversationStorageKey);
    if (activeConversation != null && activeConversation.contains('"pluginId":"$pluginId"')) {
      await _secureStorage.delete(key: _conversationStorageKey);
    }
    final pendingRuntime = _runtimeLoads.remove(pluginId);
    if (pendingRuntime != null) {
      try { await pendingRuntime; } catch (_) { /* failed lazy load is already isolated */ }
    }
    await _runtimes.remove(pluginId)?.dispose();
    registry.unregister(pluginId);
    final pluginDirectory = Directory('${_root.path}/plugins/$pluginId');
    if (await pluginDirectory.exists()) {
      // Remove every retained version, including rollback packages, so an
      // uninstall cannot silently resurrect an older release at next startup.
      await pluginDirectory.delete(recursive: true);
    }
    _installed.remove(pluginId);
    modelHub.removePlugin(pluginId);
    await _secureStorage.delete(key: _enabledStorageId(pluginId));
    final storedValues = await _secureStorage.readAll();
    final settingPrefix = 'michael.plugin.setting.$pluginId.';
    for (final key in storedValues.keys) {
      if (key.startsWith(settingPrefix) ||
          key == 'michael.plugin.settings.$pluginId') {
        await _secureStorage.delete(key: key);
      }
    }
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
    final pending = _runtimeLoads.values.toList(growable: false);
    _runtimeLoads.clear();
    for (final load in pending) {
      try { await load; } catch (_) { /* startup/chat teardown must continue */ }
    }
    for (final runtime in _runtimes.values) {
      await runtime.dispose();
    }
    _runtimes.clear();
    await modelHub.dispose();
  }
}
