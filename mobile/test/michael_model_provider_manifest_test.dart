import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

String _manifest({
  String role = 'general',
  String adapterPath = 'adapters/provider.js',
  String providerId = 'com.example.qwen.provider',
  String engine = 'llama.cpp',
  String execution = 'on-device',
  String capabilities = '"chat.completions", "streaming"',
}) => '''
{
  "schemaVersion": 1,
  "id": "com.example.modelplugin",
  "name": "Model plugin",
  "version": "1.0.0",
  "publisher": {"id": "org.example.publisher", "keyId": "test-key"},
  "host": {"minVersion": "0.3.0"},
  "api": {"min": "1.2.0"},
  "entrypoint": "main.js",
  "permissions": ["models.registerProvider"],
  "contributions": {
    "models": [{
      "id": "$providerId",
      "displayName": "Example Qwen",
      "role": "$role",
      "adapter": {
        "kind": "michael.model-provider",
        "protocolVersion": "1.0.0",
        "entrypoint": "$adapterPath"
      },
      "runtime": {
        "engine": "$engine",
        "format": ["gguf"],
        "execution": "$execution"
      },
      "capabilities": [$capabilities],
      "modelIds": ["qwen-local-7b"]
    }]
  }
}
''';

void main() {
  test('parses a model provider contribution with stable IDs', () {
    final manifest = MichaelPluginManifest.decode(_manifest());
    expect(manifest.modelProviders, hasLength(1));
    final provider = manifest.modelProviders.single;
    expect(provider.id, 'com.example.qwen.provider');
    expect(provider.role, 'general');
    expect(provider.adapter.entrypoint, 'adapters/provider.js');
    expect(provider.runtime.engine, 'llama.cpp');
    expect(provider.runtime.formats, ['gguf']);
    expect(provider.runtime.execution, 'on-device');
    expect(provider.modelIds, ['qwen-local-7b']);
  });

  test('supports role-specific knowledge and training providers', () {
    expect(MichaelPluginManifest.decode(_manifest(role: 'knowledge')).modelProviders.single.role, 'knowledge');
    expect(MichaelPluginManifest.decode(_manifest(role: 'training')).modelProviders.single.role, 'training');
  });

  test('requires explicit model provider permission', () {
    expect(
      () => MichaelPluginManifest.decode(_manifest().replaceFirst(
        '"permissions": ["models.registerProvider"]',
        '"permissions": []',
      )),
      throwsFormatException,
    );
  });

  test('rejects unsupported adapter protocol major versions', () {
    expect(
      () => MichaelPluginManifest.decode(_manifest().replaceFirst('"protocolVersion": "1.0.0"', '"protocolVersion": "2.0.0"')),
      throwsFormatException,
    );
  });

  test('rejects unknown provider roles', () {
    expect(() => MichaelPluginManifest.decode(_manifest(role: 'voice')), throwsFormatException);
  });

  test('rejects unsafe adapter paths', () {
    expect(() => MichaelPluginManifest.decode(_manifest(adapterPath: '../escape.js')), throwsFormatException);
    expect(() => MichaelPluginManifest.decode(_manifest(adapterPath: r'adapters\escape.js')), throwsFormatException);
  });

  test('rejects unknown runtime capabilities', () {
    expect(() => MichaelPluginManifest.decode(_manifest(capabilities: '"chat.completions", "native.shell"')), throwsFormatException);
  });

  test('rejects invalid runtime execution mode', () {
    expect(() => MichaelPluginManifest.decode(_manifest(execution: 'cloud-fallback')), throwsFormatException);
  });

  test('keeps existing plugins valid when models contribution is absent', () {
    const legacy = '''
    {
      "schemaVersion": 1,
      "id": "com.example.legacy",
      "name": "Legacy",
      "version": "1.0.0",
      "publisher": {"id": "org.example.publisher", "keyId": "legacy-key"},
      "host": {"minVersion": "0.3.0"},
      "api": {"min": "1.2.0"},
      "entrypoint": "main.js",
      "permissions": [],
      "contributions": {}
    }
    ''';
    expect(MichaelPluginManifest.decode(legacy).modelProviders, isEmpty);
  });
}
