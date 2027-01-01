import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_model_execution_bridge.dart';
import 'package:michael_mobile/plugins/michael_model_hub_registry.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

class _QwenRuntime implements MichaelModelRuntimeDriver {
  @override
  String get engine => 'llama.cpp.android';

  @override
  Set<String> get formats => const {'gguf'};

  @override
  Set<String> get executionModes => const {'on-device'};

  @override
  bool hasModel(String modelId) =>
      modelId == 'qwen2.5-0.5b-instruct-q4km';

  @override
  Stream<String> generate(MichaelModelRuntimeRequest request) async* {
    yield 'Qwen runtime smoke test';
  }
}

void main() {
  test('built-in Qwen provider matches the Android GGUF runtime contract', () {
    final provider = MichaelPluginModelProviderContribution.fromJson({
      'id': 'com.michael.qwen.local',
      'displayName': 'Qwen محلی · 0.5B',
      'role': 'general',
      'adapter': {
        'kind': 'michael.model-provider',
        'protocolVersion': '1.0.0',
        'entrypoint': 'builtin/qwen-adapter',
      },
      'runtime': {
        'engine': 'llama.cpp.android',
        'format': ['gguf'],
        'execution': 'on-device',
      },
      'capabilities': ['chat.completions'],
      'modelIds': ['qwen2.5-0.5b-instruct-q4km'],
    });

    final bridge = MichaelModelExecutionBridge();
    bridge.registerDriver(_QwenRuntime());

    expect(provider.runtime.engine, 'llama.cpp.android');
    expect(bridge.canExecute(provider), isTrue);
    expect(
      bridge.canExecute(
        provider,
        modelId: 'qwen2.5-0.5b-instruct-q4km',
      ),
      isTrue,
    );
    expect(
      bridge.canExecute(provider, modelId: 'another-model'),
      isFalse,
    );
  });
}
