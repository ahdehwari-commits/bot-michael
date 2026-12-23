import 'dart:convert';
import 'dart:io';

import 'package:flutter_js_runtime/flutter_js_runtime.dart';

import 'michael_plugin_manifest.dart';
import 'michael_model_execution_bridge.dart';

/// Host API 1.3.0: bounded presentation, shared voice-output, live vision and motion follow-up intents.
/// Executes a trusted, already-verified plugin entrypoint in a per-plugin
/// JavaScript interpreter. No fetch/XHR or native channel is exposed here.
///
/// The script receives JSON context and returns JSON intents. The host must
/// validate every returned intent against granted permissions and route robot
/// requests through MichaelSafetySupervisor.
class MichaelPluginJsRuntime implements MichaelModelAdapterExecutor {
  JavascriptRuntime? _runtime;
  String? _pluginId;
  String? _activeModelAdapterEntryPoint;

  static const int maxScriptBytes = 1024 * 1024;
  static const int maxInputBytes = 1536 * 1024;
  static const int maxOutputBytes = 32 * 1024;

  bool get isLoaded => _runtime != null;
  String? get pluginId => _pluginId;

  Future<void> load({
    required MichaelPluginManifest manifest,
    required Directory packageDirectory,
  }) async {
    await dispose();
    final entrypoint = File(
      '${packageDirectory.path}/${manifest.entrypoint}',
    );
    if (!await entrypoint.exists()) {
      throw StateError('Plugin entrypoint is missing.');
    }
    final sourceBytes = await entrypoint.readAsBytes();
    if (sourceBytes.isEmpty || sourceBytes.length > maxScriptBytes) {
      throw const FormatException('Plugin script size is outside allowed limits.');
    }
    final source = utf8.decode(sourceBytes);

    final runtime = getJavascriptRuntime(xhr: false);
    try {
      runtime.evaluate('''
        globalThis.MichaelPluginContext = Object.freeze({
          pluginId: ${jsonEncode(manifest.id)},
          apiVersion: ${jsonEncode('1.3.0')}
        });
      ''');
      runtime.evaluate(source);

      final validation = runtime.evaluate('''
        JSON.stringify({
          valid: typeof globalThis.MichaelPlugin === 'object' &&
            globalThis.MichaelPlugin !== null,
          onCommand: typeof globalThis.MichaelPlugin?.onCommand === 'function',
          onTick: typeof globalThis.MichaelPlugin?.onTick === 'function'
        })
      ''');
      final decoded = jsonDecode(validation.stringResult);
      if (decoded is! Map<String, dynamic> || decoded['valid'] != true) {
        throw const FormatException(
          'Plugin must register globalThis.MichaelPlugin.',
        );
      }
      _runtime = runtime;
      _pluginId = manifest.id;
    } catch (_) {
      runtime.dispose();
      rethrow;
    }
  }

  Future<void> loadModelAdapter({
    required MichaelPluginModelProviderContribution contribution,
    required Directory packageDirectory,
  }) async {
    final runtime = _runtime;
    if (runtime == null) throw StateError('Plugin runtime is not loaded.');
    final entrypoint = contribution.adapter.entrypoint;
    if (_activeModelAdapterEntryPoint == entrypoint) return;
    final adapterFile = File('${packageDirectory.path}/$entrypoint');
    if (!await adapterFile.exists()) {
      throw StateError('Signed model adapter file is missing.');
    }
    final bytes = await adapterFile.readAsBytes();
    if (bytes.isEmpty || bytes.length > 256 * 1024) {
      throw const FormatException('Model adapter source exceeds the 256 KB limit.');
    }
    final source = utf8.decode(bytes);
    runtime.evaluate(source);
    final validation = runtime.evaluate("""
      JSON.stringify({
        valid: typeof globalThis.MichaelModelAdapter === 'object' &&
          globalThis.MichaelModelAdapter !== null &&
          typeof globalThis.MichaelModelAdapter.prepare === 'function'
      })
    """);
    final decoded = jsonDecode(validation.stringResult);
    if (decoded is! Map<String, dynamic> || decoded['valid'] != true) {
      throw const FormatException('Model adapter must export MichaelModelAdapter.prepare(input).');
    }
    _activeModelAdapterEntryPoint = entrypoint;
  }

  @override
  Future<Map<String, dynamic>> prepareModelRequest({
    required String pluginId,
    required String entrypoint,
    required Map<String, dynamic> input,
  }) async {
    final runtime = _runtime;
    if (runtime == null || pluginId != _pluginId ||
        _activeModelAdapterEntryPoint != entrypoint) {
      throw StateError('The requested signed model adapter is not loaded.');
    }
    final encodedInput = jsonEncode(input);
    if (utf8.encode(encodedInput).length > maxInputBytes) {
      throw const FormatException('Model adapter input exceeds the host limit.');
    }
    final result = runtime.evaluate("""
      (function() {
        const adapter = globalThis.MichaelModelAdapter;
        const value = adapter.prepare($encodedInput);
        if (value && typeof value.then === 'function') {
          throw new Error('Async adapter preparation is not supported by protocol 1.0.');
        }
        return value === undefined ? null : JSON.stringify(value);
      })()
    """);
    final output = result.stringResult;
    if (output.isEmpty || output == 'null' || output == 'undefined' ||
        utf8.encode(output).length > maxOutputBytes) {
      throw const FormatException('Model adapter returned an empty or oversized response.');
    }
    final decoded = jsonDecode(output);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Model adapter must return a JSON object.');
    }
    return decoded;
  }

  Map<String, dynamic>? invokeCommand(
    String commandId,
    Map<String, dynamic> context, {
    Map<String, dynamic> settings = const <String, dynamic>{},
  }) =>
      _invoke('onCommand', {
        'commandId': commandId,
        'context': {...context, 'settings': settings},
      });

  Map<String, dynamic>? tick(Map<String, dynamic> context) =>
      _invoke('onTick', {'context': context});

  /// Delivers host-validated hardware results back to the plugin as JSON.
  /// This callback has no direct access to platform channels or device APIs.
  /// Requests optional domain context from a plugin before the main AI call.
  Map<String, dynamic>? invokeContext(
    String message, {
    List<Map<String, dynamic>> knowledgeRecords = const <Map<String, dynamic>>[],
  }) =>
      _invoke('onContext', {
        'message': message,
        'context': {
          'locale': 'fa-IR',
          'source': 'michael.ai',
          'approvedKnowledge': knowledgeRecords.take(80).toList(growable: false),
        },
      });

  /// Invokes a manifest-declared home contribution without leaving the main chat.
  Map<String, dynamic>? invokeHomeAction({
    required String contributionId,
    required String source,
    String? actionId,
    Map<String, dynamic> settings = const <String, dynamic>{},
  }) =>
      _invoke('onHomeAction', {
        'contributionId': contributionId,
        'source': source,
        'actionId': actionId ?? contributionId,
        'settings': settings,
        'context': {'locale': 'fa-IR', 'source': 'michael.home'},
      });

  Map<String, dynamic>? invokeSettingChanged({
    required String settingId,
    required Object value,
    Map<String, dynamic> settings = const <String, dynamic>{},
  }) =>
      _invoke('onSettingChanged', {
        'settingId': settingId,
        'value': value,
        'settings': settings,
        'context': {'locale': 'fa-IR', 'source': 'michael.settings'},
      });

  /// Lets a newly installed signed version migrate its own persisted
  /// settings and active conversation state. The host validates every field
  /// against the new manifest before committing the migration.
  Map<String, dynamic>? invokeUpgrade({
    required String fromVersion,
    required String toVersion,
    Map<String, dynamic> settings = const <String, dynamic>{},
    Map<String, dynamic>? conversationState,
  }) =>
      _invoke('onUpgrade', {
        'fromVersion': fromVersion,
        'toVersion': toVersion,
        'settings': settings,
        if (conversationState != null) 'conversationState': conversationState,
        'context': {'locale': 'fa-IR', 'source': 'michael.plugin.upgrade'},
      });

  /// Sends a user message to the plugin that owns the active host conversation.
  /// The opaque state is host-persisted JSON; the plugin owns its schema.
  Map<String, dynamic>? invokeConversationMessage(
    String message,
    Map<String, dynamic> state, {
    Map<String, dynamic> settings = const <String, dynamic>{},
  }) =>
      _invoke('onConversationMessage', {
        'message': message,
        'state': state,
        'settings': settings,
        'context': {'locale': 'fa-IR', 'source': 'michael.chat'},
      });

  Map<String, dynamic>? invokeHardwareResult(
    List<Map<String, dynamic>> results, {
    Map<String, dynamic> context = const <String, dynamic>{},
  }) =>
      _invoke('onHardwareResult', {
        'context': <String, dynamic>{
          ...context,
          'hardwareResults': results,
        },
      });

  Map<String, dynamic>? _invoke(
    String method,
    Map<String, dynamic> input,
  ) {
    final runtime = _runtime;
    if (runtime == null) throw StateError('No plugin is loaded.');
    final encodedInput = jsonEncode(input);
    if (utf8.encode(encodedInput).length > maxInputBytes) {
      throw const FormatException('Plugin input exceeds allowed size.');
    }

    final result = runtime.evaluate('''
      (function() {
        const plugin = globalThis.MichaelPlugin;
        if (typeof plugin[${jsonEncode(method)}] !== 'function') return null;
        const value = plugin[${jsonEncode(method)}](${encodedInput});
        return value === undefined ? null : JSON.stringify(value);
      })()
    ''');
    final output = result.stringResult;
    if (output.isEmpty || output == 'null' || output == 'undefined') {
      return null;
    }
    if (utf8.encode(output).length > maxOutputBytes) {
      throw const FormatException('Plugin output exceeds allowed size.');
    }
    final decoded = jsonDecode(output);
    if (decoded == null) return null;
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Plugin must return a JSON object or null.');
    }
    return decoded;
  }

  Future<void> dispose() async {
    _runtime?.dispose();
    _runtime = null;
    _pluginId = null;
    _activeModelAdapterEntryPoint = null;
  }
}
