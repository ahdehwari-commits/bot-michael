import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

Map<String, dynamic> providerJson({
  Object? tasks,
  Object? priority,
}) => <String, dynamic>{
  'id': 'org.example.training',
  'displayName': 'Local trainer',
  'role': 'training',
  'adapter': {
    'kind': 'michael.model-provider',
    'protocolVersion': '1.0.0',
    'entrypoint': 'adapter.js',
  },
  'runtime': {
    'engine': 'llama.cpp.android',
    'format': ['gguf'],
    'execution': 'on-device',
  },
  'capabilities': ['chat.completions'],
  'modelIds': ['tiny-model'],
  if (tasks != null) 'tasks': tasks,
  if (priority != null) 'priority': priority,
};

void main() {
  group('model provider task routing metadata', () {
    test('parses declared tasks and priority', () {
      final provider = MichaelPluginModelProviderContribution.fromJson(
        providerJson(tasks: ['grammar', 'translation'], priority: 12),
      );
      expect(provider.tasks, {'grammar', 'translation'});
      expect(provider.priority, 12);
    });

    test('keeps older manifests compatible with all supported tasks', () {
      final provider = MichaelPluginModelProviderContribution.fromJson(
        providerJson(),
      );
      expect(provider.tasks, {
        'dialogue', 'vocabulary', 'grammar', 'translation', 'review',
      });
      expect(provider.priority, 1000);
    });

    test('accepts namespaced plugin tasks', () {
      final provider = MichaelPluginModelProviderContribution.fromJson(
        providerJson(tasks: ['org.example.pronunciation']),
      );
      expect(provider.tasks, {'org.example.pronunciation'});
    });

    test('rejects unknown bare task identifiers', () {
      expect(
        () => MichaelPluginModelProviderContribution.fromJson(
          providerJson(tasks: ['hallucination']),
        ),
        throwsFormatException,
      );
    });

    test('rejects invalid priorities', () {
      expect(
        () => MichaelPluginModelProviderContribution.fromJson(
          providerJson(priority: -1),
        ),
        throwsFormatException,
      );
      expect(
        () => MichaelPluginModelProviderContribution.fromJson(
          providerJson(priority: 10001),
        ),
        throwsFormatException,
      );
    });
  });
}
