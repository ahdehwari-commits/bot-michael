import 'dart:async';

import 'michael_model_hub_registry.dart';
import 'michael_plugin_manifest.dart';

class MichaelModelCompletionRequest {
  const MichaelModelCompletionRequest({
    required this.providerId,
    required this.modelId,
    required this.prompt,
    this.history = const <Map<String, String>>[],
    this.maxTokens = 512,
    this.temperature = 0.7,
  });
  final String providerId;
  final String modelId;
  final String prompt;
  final List<Map<String, String>> history;
  final int maxTokens;
  final double temperature;
  Map<String, dynamic> toJson() => {
    'providerId': providerId,
    'modelId': modelId,
    'prompt': prompt,
    'history': history,
    'options': {'maxTokens': maxTokens, 'temperature': temperature},
  };
}

class MichaelModelRuntimeRequest {
  const MichaelModelRuntimeRequest({
    required this.providerId,
    required this.engine,
    required this.format,
    required this.execution,
    required this.modelId,
    required this.prompt,
    required this.history,
    required this.maxTokens,
    required this.temperature,
  });
  final String providerId;
  final String engine;
  final String format;
  final String execution;
  final String modelId;
  final String prompt;
  final List<Map<String, String>> history;
  final int maxTokens;
  final double temperature;
}

/// Implemented by trusted host code. Plugins never receive a driver instance.
abstract interface class MichaelModelRuntimeDriver {
  String get engine;
  Set<String> get formats;
  Set<String> get executionModes;
  /// True only when this driver can load the exact declared model ID locally.
  /// A runtime binary alone is not enough to mark a provider ready.
  bool hasModel(String modelId);
  Stream<String> generate(MichaelModelRuntimeRequest request);
}

/// Executes only the signed adapter's JSON transformation function.
abstract interface class MichaelModelAdapterExecutor {
  Future<Map<String, dynamic>> prepareModelRequest({
    required String pluginId,
    required String entrypoint,
    required Map<String, dynamic> input,
  });
}

class MichaelModelExecutionBridge {
  final Map<String, MichaelModelRuntimeDriver> _drivers = {};
  List<String> get registeredEngines => List.unmodifiable(_drivers.keys);

  void registerDriver(MichaelModelRuntimeDriver driver) {
    final id = driver.engine.trim();
    if (id.isEmpty || id.length > 64) {
      throw ArgumentError.value(driver.engine, 'engine', 'Invalid runtime engine ID.');
    }
    _drivers[id] = driver;
  }

  void unregisterDriver(String engine) => _drivers.remove(engine);

  bool canExecute(MichaelPluginModelProviderContribution provider, {String? modelId}) {
    final driver = _drivers[provider.runtime.engine];
    return driver != null &&
        provider.runtime.formats.any(driver.formats.contains) &&
        driver.executionModes.contains(provider.runtime.execution) &&
        (modelId == null
            ? provider.modelIds.any(driver.hasModel)
            : provider.modelIds.contains(modelId) && driver.hasModel(modelId)) &&
        provider.capabilities.contains('chat.completions');
  }

  Stream<String> streamCompletion({
    required MichaelModelProviderEntry provider,
    required MichaelModelCompletionRequest request,
    required MichaelModelAdapterExecutor adapter,
  }) async* {
    if (!provider.selectable) throw StateError('Model provider is not ready or its plugin is disabled.');
    if (provider.id != request.providerId) {
      throw ArgumentError('Completion request provider ID does not match the selected provider.');
    }
    final contribution = provider.contribution;
    if (!contribution.modelIds.contains(request.modelId)) {
      throw ArgumentError('Model ID is not declared by this provider.');
    }
    if (request.prompt.trim().isEmpty || request.prompt.length > 64000) {
      throw ArgumentError('Prompt is empty or exceeds the 64 KB limit.');
    }
    if (request.history.length > 24 ||
        request.history.any((item) =>
            !const {'user', 'assistant', 'system'}.contains(item['role']) ||
            (item['content']?.length ?? 0) > 16000)) {
      throw ArgumentError('Conversation history is invalid or exceeds its limits.');
    }
    if (request.maxTokens < 1 || request.maxTokens > 8192 ||
        !request.temperature.isFinite ||
        request.temperature < 0 || request.temperature > 2) {
      throw ArgumentError('Model generation options are outside supported limits.');
    }

    final driver = _drivers[contribution.runtime.engine];
    if (driver == null ||
        !contribution.runtime.formats.any(driver.formats.contains) ||
        !driver.executionModes.contains(contribution.runtime.execution)) {
      throw StateError('No compatible native runtime is registered for ${contribution.runtime.engine}.');
    }
    if (!driver.hasModel(request.modelId)) {
      throw StateError('The selected model is not installed or loadable on this device: ${request.modelId}.');
    }
    if (!contribution.capabilities.contains('chat.completions')) {
      throw StateError('This provider does not declare chat.completions.');
    }

    final prepared = await adapter.prepareModelRequest(
      pluginId: provider.pluginId,
      entrypoint: contribution.adapter.entrypoint,
      input: request.toJson(),
    );
    final preparedModelId = prepared['modelId'];
    final prompt = prepared['prompt'];
    final rawOptions = prepared['options'];
    if (preparedModelId is! String ||
        !contribution.modelIds.contains(preparedModelId) ||
        prompt is! String ||
        prompt.trim().isEmpty ||
        prompt.length > 64000 ||
        rawOptions is! Map<String, dynamic>) {
      throw const FormatException('The signed model adapter returned an invalid runtime request.');
    }
    if (!driver.hasModel(preparedModelId)) {
      throw StateError('The adapter selected a model that is not installed or loadable on this device: $preparedModelId.');
    }
    final maxTokensValue = rawOptions['maxTokens'] ?? request.maxTokens;
    final temperatureValue = rawOptions['temperature'] ?? request.temperature;
    if (maxTokensValue is! num ||
        maxTokensValue.toInt() < 1 ||
        maxTokensValue.toInt() > 8192 ||
        temperatureValue is! num ||
        !temperatureValue.isFinite ||
        temperatureValue < 0 ||
        temperatureValue > 2) {
      throw const FormatException('The model adapter returned invalid generation options.');
    }

    final runtimeRequest = MichaelModelRuntimeRequest(
      providerId: provider.id,
      engine: contribution.runtime.engine,
      format: contribution.runtime.formats.firstWhere(driver.formats.contains),
      execution: contribution.runtime.execution,
      modelId: preparedModelId,
      prompt: prompt,
      history: request.history,
      maxTokens: maxTokensValue.toInt(),
      temperature: temperatureValue.toDouble(),
    );
    var outputCharacters = 0;
    await for (final chunk in driver.generate(runtimeRequest)) {
      if (chunk.isEmpty) continue;
      outputCharacters += chunk.length;
      if (outputCharacters > 2 * 1024 * 1024) {
        throw const FormatException('Model output exceeded the 2 MB host limit.');
      }
      yield chunk;
    }
  }
}
