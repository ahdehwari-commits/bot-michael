import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';
import 'package:michael_mobile/plugins/michael_plugin_registry.dart';

const manifestJson = '''
{
  "schemaVersion": 1,
  "id": "com.michael.skills.soccer",
  "name": "مهارت فوتبال",
  "version": "1.0.0",
  "api": {"min": "1.0.0", "max": "1.x"},
  "entrypoint": "runtime/main.js",
  "permissions": ["camera.frames.read", "robot.intent.request"],
  "contributions": {
    "commands": [{
      "id": "start-soccer",
      "phrases": ["فوتبالیست شو", "ربات فوتبالیست شو"],
      "skill": "soccer.start"
    }],
    "home": [{
      "id": "soccer.status",
      "kind": "status",
      "title": "وضعیت فوتبال",
      "source": "soccer.status"
    }],
    "settings": [{
      "id": "soccer.ball-color",
      "kind": "color-sample",
      "label": "رنگ توپ"
    }]
  }
}
''';

void main() {
  group('MichaelPluginManifest', () {
    test('parses commands and integrated UI contributions', () {
      final manifest = MichaelPluginManifest.decode(manifestJson);
      expect(manifest.id, 'com.michael.skills.soccer');
      expect(manifest.commands.single.skill, 'soccer.start');
      expect(manifest.homeContributions.single.title, 'وضعیت فوتبال');
      expect(manifest.settingsContributions.single.label, 'رنگ توپ');
      expect(manifest.permissions, contains('robot.intent.request'));
    });

    test('rejects unsafe entrypoints', () {
      final source = manifestJson.replaceFirst(
        'runtime/main.js',
        '../outside.js',
      );
      expect(
        () => MichaelPluginManifest.decode(source),
        throwsFormatException,
      );
    });

    test('rejects unsupported manifest schemas', () {
      final source = manifestJson.replaceFirst('"schemaVersion": 1', '"schemaVersion": 2');
      expect(
        () => MichaelPluginManifest.decode(source),
        throwsFormatException,
      );
    });
  });

  group('MichaelPluginRegistry', () {
    test('only enabled plugins contribute commands and home content', () {
      final manifest = MichaelPluginManifest.decode(manifestJson);
      final registry = MichaelPluginRegistry();
      registry.register(manifest);
      expect(registry.resolveCommand('فوتبالیست شو'), isNull);
      expect(registry.homeContributions, isEmpty);

      registry.setEnabled(manifest.id, true);
      expect(
        registry.resolveCommand('لطفا فوتبالیست شو')?.skill,
        'soccer.start',
      );
      expect(registry.homeContributions.single.id, 'soccer.status');
    });

    test('rejects duplicate plugin ids and incompatible host API', () {
      final manifest = MichaelPluginManifest.decode(manifestJson);
      final registry = MichaelPluginRegistry();
      registry.register(manifest);
      expect(() => registry.register(manifest), throwsStateError);

      final newerHost = MichaelPluginRegistry(hostApiVersion: '0.9.0');
      expect(() => newerHost.register(manifest), throwsStateError);
    });

    test('unregister removes only that plugin contribution', () {
      final manifest = MichaelPluginManifest.decode(manifestJson);
      final registry = MichaelPluginRegistry();
      registry.register(manifest, enabled: true);
      expect(registry.unregister(manifest.id), isTrue);
      expect(registry.resolveCommand('فوتبالیست شو'), isNull);
    });
  });
}
