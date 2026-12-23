import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Dart bridge for signed native DEX modules installed in app-private storage.
class MichaelNativeModuleHost {
  static const MethodChannel _channel =
      MethodChannel('com.michael.robot.michael/native_modules');

  static final RegExp _validId =
      RegExp(r'^[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+){1,}$');
  static final RegExp _validVersion =
      RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$');
  static final RegExp _validClass =
      RegExp(r'^[A-Za-z_$][A-Za-z0-9_$.]*$');
  static final RegExp _validMethod =
      RegExp(r'^[A-Za-z][A-Za-z0-9_]*$');

  Future<Map<String, Object?>> load({
    required String moduleId,
    required String version,
    required String entrypoint,
    required File dexFile,
  }) async {
    _validateIdentity(moduleId, version, entrypoint);
    final support = await getApplicationSupportDirectory();
    final root = await Directory(
      '\${support.path}/michael_native_modules',
    ).create(recursive: true);
    final canonicalRoot = await root.resolveSymbolicLinks();
    final canonicalDex = await dexFile.resolveSymbolicLinks();
    if (!canonicalDex.startsWith('\$canonicalRoot\${Platform.pathSeparator}') ||
        !canonicalDex.toLowerCase().endsWith('.dex')) {
      throw const FormatException(
        'Native DEX must be inside Michael private module storage.',
      );
    }
    final size = await File(canonicalDex).length();
    if (size == 0 || size > 32 * 1024 * 1024) {
      throw const FormatException('Native DEX size is outside allowed limits.');
    }
    final result = await _channel.invokeMapMethod<String, Object?>(
      'loadDexModule',
      <String, Object?>{
        'moduleId': moduleId,
        'version': version,
        'entrypoint': entrypoint,
        'dexPath': canonicalDex,
      },
    );
    if (result == null || result['loaded'] != true) {
      throw StateError('Android host did not confirm native module activation.');
    }
    return result;
  }

  Future<Object?> invokeFromPlugin({
    required String moduleId,
    required String pluginId,
    required String method,
    Object? arguments,
  }) {
    if (!_validId.hasMatch(moduleId) ||
        !_validId.hasMatch(pluginId) ||
        !_validMethod.hasMatch(method)) {
      throw const FormatException('Native module invocation metadata is invalid.');
    }
    return _channel.invokeMethod<Object?>(
      'invokeNativeModule',
      <String, Object?>{
        'pluginId': pluginId,
        'methodName': '\$moduleId.\$method',
        'arguments': arguments,
      },
    );
  }

  Future<bool> unload(String moduleId) async {
    if (!_validId.hasMatch(moduleId)) {
      throw const FormatException('Native module ID is invalid.');
    }
    return await _channel.invokeMethod<bool>(
          'unloadDexModule',
          <String, Object?>{'moduleId': moduleId},
        ) ??
        false;
  }

  Future<List<String>> loadedModules() async {
    final values = await _channel.invokeListMethod<String>('nativeModuleStatus');
    return values ?? const <String>[];
  }

  Future<T?> invoke<T>({
    required String moduleId,
    required String method,
    Object? arguments,
  }) {
    if (!_validId.hasMatch(moduleId) || !_validMethod.hasMatch(method)) {
      throw const FormatException('Native module method identity is invalid.');
    }
    return _channel.invokeMethod<T>('\$moduleId.\$method', arguments);
  }

  void _validateIdentity(String moduleId, String version, String entrypoint) {
    if (!_validId.hasMatch(moduleId) ||
        !_validVersion.hasMatch(version) ||
        !_validClass.hasMatch(entrypoint)) {
      throw const FormatException('Native module metadata is invalid.');
    }
  }
}
