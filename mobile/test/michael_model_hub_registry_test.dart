import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_model_hub_registry.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

MichaelPluginModelProviderContribution _provider({
  String id = 'com.example.qwen.provider',
  String role = 'general',
}) => MichaelPluginModelProviderContribution.fromJson({
  'id': id,
  'displayName': 'Qwen Local',
  'role': role,
  'adapter': {'kind': 'michael.model-provider', 'protocolVersion': '1.0.0', 'entrypoint': 'adapter.js'},
  'runtime': {'engine': 'llama.cpp', 'format': ['gguf'], 'execution': 'on-device'},
  'capabilities': ['chat.completions'],
  'modelIds': ['qwen-local'],
});

void main() {
  late MichaelModelHubRegistry registry;
  setUp(() => registry = MichaelModelHubRegistry());
  tearDown(() => registry.dispose());

  test('registers providers dynamically by role', () {
    registry.registerPlugin(pluginId: 'com.example.plugin', pluginName: 'Example', enabled: true,
      contributions: [_provider(), _provider(id: 'com.example.knowledge.provider', role: 'knowledge')]);
    expect(registry.providers, hasLength(2));
    expect(registry.providersForRole('general').single.id, 'com.example.qwen.provider');
    expect(registry.providersForRole('knowledge').single.role, 'knowledge');
  });

  test('providers are not selectable until ready', () {
    registry.registerPlugin(pluginId: 'com.example.plugin', pluginName: 'Example', enabled: true, contributions: [_provider()]);
    expect(registry.providers.single.state, MichaelModelProviderState.installed);
    expect(registry.providers.single.selectable, isFalse);
    registry.setProviderState('com.example.qwen.provider', MichaelModelProviderState.ready);
    expect(registry.providers.single.selectable, isTrue);
  });

  test('re-registering a provider invalidates previous readiness', () {
    registry.registerPlugin(pluginId: 'com.example.plugin', pluginName: 'Example', enabled: true, contributions: [_provider()]);
    registry.setProviderState('com.example.qwen.provider', MichaelModelProviderState.ready);
    expect(registry.providers.single.selectable, isTrue);
    registry.registerPlugin(pluginId: 'com.example.plugin', pluginName: 'Example', enabled: true, contributions: [_provider()]);
    expect(registry.providers.single.state, MichaelModelProviderState.installed);
    expect(registry.providers.single.selectable, isFalse);
  });

  test('disabled plugins are hidden from role selectors', () {
    registry.registerPlugin(pluginId: 'com.example.plugin', pluginName: 'Example', enabled: true, contributions: [_provider(role: 'training')]);
    registry.setPluginEnabled('com.example.plugin', false);
    expect(registry.providersForRole('training'), isEmpty);
  });

  test('uninstall removes provider contributions', () {
    registry.registerPlugin(pluginId: 'com.example.plugin', pluginName: 'Example', enabled: true, contributions: [_provider()]);
    registry.removePlugin('com.example.plugin');
    expect(registry.providers, isEmpty);
  });

  test('provider IDs cannot collide across plugins', () {
    registry.registerPlugin(pluginId: 'com.example.one', pluginName: 'One', enabled: true, contributions: [_provider()]);
    expect(() => registry.registerPlugin(pluginId: 'com.example.two', pluginName: 'Two', enabled: true, contributions: [_provider()]), throwsStateError);
  });
}
