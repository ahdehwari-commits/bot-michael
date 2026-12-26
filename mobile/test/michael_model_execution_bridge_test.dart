import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_model_execution_bridge.dart';
import 'package:michael_mobile/plugins/michael_model_hub_registry.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

class _FakeAdapter implements MichaelModelAdapterExecutor {
  @override
  Future<Map<String, dynamic>> prepareModelRequest({
    required String pluginId,
    required String entrypoint,
    required Map<String, dynamic> input,
  }) async => {
    'modelId': input['modelId'],
    'prompt': 'Prepared: ${input['prompt']}',
    'options': input['options'],
  };
}

class _AlternateModelAdapter implements MichaelModelAdapterExecutor {
  @override
  Future<Map<String, dynamic>> prepareModelRequest({
    required String pluginId,
    required String entrypoint,
    required Map<String, dynamic> input,
  }) async => {
    'modelId': 'other-model',
    'prompt': 'Prepared: ${input['prompt']}',
    'options': input['options'],
  };
}

class _EmptyModelDriver implements MichaelModelRuntimeDriver {
  @override
  String get engine => 'test.engine';
  @override
  Set<String> get formats => {'gguf'};
  @override
  Set<String> get executionModes => {'on-device'};
  @override
  bool hasModel(String modelId) => false;
  @override
  Stream<String> generate(MichaelModelRuntimeRequest request) async* {}
}

class _FakeDriver implements MichaelModelRuntimeDriver {
  @override
  String get engine => 'test.engine';
  @override
  Set<String> get formats => {'gguf'};
  @override
  Set<String> get executionModes => {'on-device'};
  @override
  bool hasModel(String modelId) => modelId == 'test-model';
  MichaelModelRuntimeRequest? lastRequest;
  @override
  Stream<String> generate(MichaelModelRuntimeRequest request) async* {
    lastRequest = request;
    yield 'مایکل ';
    yield 'آماده است';
  }
}

MichaelModelProviderEntry _provider() {
  const contribution = MichaelPluginModelProviderContribution(
    id: 'com.example.test.provider',
    displayName: 'Test model',
    role: 'general',
    adapter: MichaelPluginModelAdapterDeclaration(
      kind: 'michael.model-provider',
      protocolVersion: '1.0.0',
      entrypoint: 'adapter.js',
    ),
    runtime: MichaelPluginModelRuntimeDeclaration(
      engine: 'test.engine',
      formats: ['gguf'],
      execution: 'on-device',
    ),
    capabilities: {'chat.completions', 'streaming'},
    modelIds: ['test-model', 'other-model'],
  );
  return const MichaelModelProviderEntry(
    pluginId: 'com.example.plugin',
    pluginName: 'Test plugin',
    enabled: true,
    contribution: contribution,
    state: MichaelModelProviderState.ready,
  );
}

void main() {
  test('routes validated adapter requests through the matching host driver', () async {
    final bridge = MichaelModelExecutionBridge();
    final driver = _FakeDriver();
    bridge.registerDriver(driver);
    final chunks = await bridge.streamCompletion(
      provider: _provider(),
      request: const MichaelModelCompletionRequest(
        providerId: 'com.example.test.provider',
        modelId: 'test-model',
        prompt: 'سلام',
      ),
      adapter: _FakeAdapter(),
    ).toList();
    expect(chunks.join(), 'مایکل آماده است');
    expect(driver.lastRequest?.prompt, 'Prepared: سلام');
    expect(driver.lastRequest?.engine, 'test.engine');
  });

  test('rejects an adapter-selected model that is declared but not installed', () async {
    final bridge = MichaelModelExecutionBridge()..registerDriver(_FakeDriver());
    await expectLater(
      bridge.streamCompletion(
        provider: _provider(),
        request: const MichaelModelCompletionRequest(
          providerId: 'com.example.test.provider',
          modelId: 'test-model',
          prompt: 'سلام',
        ),
        adapter: _AlternateModelAdapter(),
      ).toList(),
      throwsStateError,
    );
  });

  test('does not mark a provider ready when runtime has no declared model installed', () {
    final bridge = MichaelModelExecutionBridge()..registerDriver(_EmptyModelDriver());
    expect(bridge.canExecute(_provider().contribution), isFalse);
  });

  test('fails closed when a native runtime is missing', () async {
    final bridge = MichaelModelExecutionBridge();
    await expectLater(
      bridge.streamCompletion(
        provider: _provider(),
        request: const MichaelModelCompletionRequest(
          providerId: 'com.example.test.provider',
          modelId: 'test-model',
          prompt: 'سلام',
        ),
        adapter: _FakeAdapter(),
      ).toList(),
      throwsStateError,
    );
  });

  test('rejects model IDs not declared by the provider', () async {
    final bridge = MichaelModelExecutionBridge()..registerDriver(_FakeDriver());
    await expectLater(
      bridge.streamCompletion(
        provider: _provider(),
        request: const MichaelModelCompletionRequest(
          providerId: 'com.example.test.provider',
          modelId: 'not-declared',
          prompt: 'سلام',
        ),
        adapter: _FakeAdapter(),
      ).toList(),
      throwsArgumentError,
    );
  });

  test('rejects oversized prompts', () async {
    final bridge = MichaelModelExecutionBridge()..registerDriver(_FakeDriver());
    await expectLater(
      bridge.streamCompletion(
        provider: _provider(),
        request: MichaelModelCompletionRequest(
          providerId: 'com.example.test.provider',
          modelId: 'test-model',
          prompt: List.filled(64001, 'x').join(),
        ),
        adapter: _FakeAdapter(),
      ).toList(),
      throwsArgumentError,
    );
  });
}
