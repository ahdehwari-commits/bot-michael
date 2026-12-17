import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';
import 'package:michael_mobile/plugins/michael_plugin_registry.dart';

const manifestJson = '''
{
  "schemaVersion": 1,
  "id": "com.michael.skills.soccer",
  "name": "مهارت فوتبال",
  "version": "1.0.0",
      "publisher": {"id": "org.michael.test", "keyId": "test-key-1"},
  "host": {"minVersion": "0.3.0", "maxVersion": "2.0.0", "minBuild": 3},
  "api": {"min": "1.0.0", "max": "1.x"},
  "platforms": {
    "android": {"support": "full"},
    "web": {"support": "partial"},
    "ios": {"support": "full"}
  },
  "hardware": {
    "required": ["camera.capture"],
    "optional": ["sensors.gyroscope"],
    "useCases": {
      "camera.capture": "تحلیل تصویر محیط",
      "sensors.gyroscope": "تخمین جهت حرکت"
    }
  },
  "entrypoint": "runtime/main.js",
  "permissions": ["camera.frames.read", "robot.intent.request", "voice.registerCommand", "home.registerWidget", "settings.registerField"],
  "contributions": {
    "context": [{"id":"soccer.expert-context","topics":["فوتبال","تمرین"],"description":"راهنمای تخصصی فوتبال"}],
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
      "kind": "text",
      "label": "رنگ توپ"
    }]
  }
}
''';

void main() {
  group('MichaelPluginManifest', () {
    test('parses cross-platform compatibility and hardware declarations', () {
      final manifest = MichaelPluginManifest.decode(manifestJson);
      expect(manifest.id, 'com.michael.skills.soccer');
      expect(manifest.commands.single.skill, 'soccer.start');
      expect(manifest.contextContributions.single.topics, contains('فوتبال'));
      expect(manifest.homeContributions.single.title, 'وضعیت فوتبال');
      expect(manifest.settingsContributions.single.label, 'رنگ توپ');
      expect(manifest.platforms['web'], MichaelPluginPlatformSupport.partial);
      expect(manifest.hardware.requiredCapabilities, contains('camera.capture'));
      expect(manifest.hardware.optionalCapabilities, contains('sensors.gyroscope'));
    });

    test('requires explicit permissions for commands, home cards and settings', () {
      final missingHomePermission = manifestJson.replaceFirst(', "home.registerWidget"', '');
      expect(
        () => MichaelPluginManifest.decode(missingHomePermission),
        throwsFormatException,
      );
      final missingSettingsPermission = manifestJson.replaceFirst(', "settings.registerField"', '');
      expect(
        () => MichaelPluginManifest.decode(missingSettingsPermission),
        throwsFormatException,
      );
      final missingCommandPermission = manifestJson.replaceFirst(', "voice.registerCommand"', '');
      expect(
        () => MichaelPluginManifest.decode(missingCommandPermission),
        throwsFormatException,
      );
    });

    test('rejects unsafe entrypoints', () {
      final source = manifestJson.replaceFirst('runtime/main.js', '../outside.js');
      expect(() => MichaelPluginManifest.decode(source), throwsFormatException);
    });

    test('rejects manifests without publisher identity', () {
      final source = manifestJson.replaceFirst(
        '"publisher": {"id": "org.michael.test", "keyId": "test-key-1"},',
        '',
      );
      expect(() => MichaelPluginManifest.decode(source), throwsFormatException);
    });

    test('rejects unsupported manifest schemas', () {
      final source = manifestJson.replaceFirst('"schemaVersion": 1', '"schemaVersion": 2');
      expect(() => MichaelPluginManifest.decode(source), throwsFormatException);
    });

    test('requires host minimum version and valid platform declarations', () {
      final noHost = manifestJson.replaceFirst(
        '"host": {"minVersion": "0.3.0", "maxVersion": "2.0.0", "minBuild": 3},',
        '',
      );
      expect(() => MichaelPluginManifest.decode(noHost), throwsFormatException);
      final unknownPlatform = manifestJson.replaceFirst('"web": {"support": "partial"}',
          '"windows": {"support": "full"}');
      expect(() => MichaelPluginManifest.decode(unknownPlatform), throwsFormatException);
    });

    test('rejects overlapping or unknown hardware declarations', () {
      final overlap = manifestJson.replaceFirst(
        '"optional": ["sensors.gyroscope"]',
        '"optional": ["camera.capture"]',
      );
      expect(() => MichaelPluginManifest.decode(overlap), throwsFormatException);
      final unknown = manifestJson.replaceFirst('camera.capture', 'camera.secret');
      expect(() => MichaelPluginManifest.decode(unknown), throwsFormatException);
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
      expect(registry.resolveCommand('لطفا فوتبالیست شو')?.skill, 'soccer.start');
      expect(registry.homeContributions.single.id, 'soccer.status');
      expect(registry.contextContributions.single.id, 'soccer.expert-context');
    });

    test('rejects duplicate ids, incompatible versions, builds and platforms', () {
      final manifest = MichaelPluginManifest.decode(manifestJson);
      final registry = MichaelPluginRegistry();
      registry.register(manifest);
      expect(() => registry.register(manifest), throwsStateError);
      expect(
        () => MichaelPluginRegistry(hostVersion: '0.2.9').register(manifest),
        throwsStateError,
      );
      expect(
        () => MichaelPluginRegistry(hostBuild: 2).register(manifest),
        throwsStateError,
      );
      expect(
        () => MichaelPluginRegistry(hostApiVersion: '2.0.0').register(manifest),
        throwsStateError,
      );
      expect(
        () => MichaelPluginRegistry(platform: 'web').register(
          MichaelPluginManifest.decode(manifestJson.replaceFirst(
            '"web": {"support": "partial"}',
            '"web": {"support": "unsupported"}',
          )),
        ),
        throwsStateError,
      );
    });

    test('unregister removes only that plugin contribution', () {
      final manifest = MichaelPluginManifest.decode(manifestJson);
      final registry = MichaelPluginRegistry();
      registry.register(manifest, enabled: true);
      expect(registry.unregister(manifest.id), isTrue);
      expect(registry.resolveCommand('فوتبالیست شو'), isNull);
    });

    test('version wildcard accepts same major and validates minimum bound', () {
      expect(michaelPluginVersionInRange(
        current: '1.8.9', minimum: '1.0.0', maximum: '1.x',
      ), isTrue);
      expect(michaelPluginVersionInRange(
        current: '1.6.0', minimum: '1.5.0', maximum: '1.x',
      ), isTrue);
      expect(michaelPluginVersionInRange(
        current: '1.4.9', minimum: '1.5.0', maximum: '1.x',
      ), isFalse);
      expect(michaelPluginVersionInRange(
        current: '2.0.0', minimum: '1.0.0', maximum: '1.x',
      ), isFalse);
    });
  });
}
