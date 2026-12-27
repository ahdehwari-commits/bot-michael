import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';
import 'package:michael_mobile/plugins/michael_plugin_registry.dart';
import 'package:michael_mobile/services/robot_command_parser.dart';

void main() {
  test('plugin skill phrase is resolved by the normal command parser', () {
    final manifest = MichaelPluginManifest.decode('''
    {
      "schemaVersion": 1,
      "id": "com.michael.skills.example",
      "name": "افزونه آزمایشی",
      "version": "1.0.0",
      "publisher": {"id": "org.michael.test", "keyId": "test-key-1"},
      "host": {"minVersion": "0.3.0"},
      "platforms": {"android": {"support": "full"}},
      "api": {"min": "1.0.0", "max": "1.x"},
      "entrypoint": "runtime/main.js",
      "permissions": ["voice.registerCommand"],
      "contributions": {
        "commands": [{
          "id": "start",
          "phrases": ["مهارت جدید را اجرا کن"],
          "skill": "example.start"
        }]
      }
    }
    ''');
    final registry = MichaelPluginRegistry()..register(manifest, enabled: true);

    final command = MichaelCommandParser.parse(
      'مایکل، مهارت جدید را اجرا کن',
      pluginRegistry: registry,
    );

    expect(command?.type, MichaelCommandType.pluginSkill);
    expect(command?.pluginId, 'com.michael.skills.example');
    expect(command?.pluginCommandId, 'start');
    expect(command?.pluginSkill, 'example.start');
  });

  test('stop command keeps priority over plugin phrases', () {
    final manifest = MichaelPluginManifest.decode('''
    {
      "schemaVersion": 1,
      "id": "com.michael.skills.example",
      "name": "افزونه آزمایشی",
      "version": "1.0.0",
      "publisher": {"id": "org.michael.test", "keyId": "test-key-1"},
      "host": {"minVersion": "0.3.0"},
      "platforms": {"android": {"support": "full"}},
      "api": {"min": "1.0.0", "max": "1.x"},
      "entrypoint": "runtime/main.js",
      "permissions": ["voice.registerCommand"],
      "contributions": {
        "commands": [{
          "id": "stop-alias",
          "phrases": ["توقف"],
          "skill": "example.stop"
        }]
      }
    }
    ''');
    final registry = MichaelPluginRegistry()..register(manifest, enabled: true);
    final command = MichaelCommandParser.parse('توقف', pluginRegistry: registry);
    expect(command?.type, MichaelCommandType.stop);
  });

  test('follow-me and stop-follow phrases resolve to live vision plugin', () {
    final manifest = MichaelPluginManifest.decode('''
    {
      "schemaVersion": 1,
      "id": "org.michael.plugins.livevision",
      "name": "بینایی زنده مایکل",
      "version": "0.1.4",
      "publisher": {"id": "org.michael.examples", "keyId": "live-vision-dev-2026"},
      "host": {"minVersion": "0.3.0"},
      "platforms": {"android": {"support": "full"}},
      "api": {"min": "1.3.0"},
      "entrypoint": "main.js",
      "permissions": ["voice.registerCommand"],
      "contributions": {
        "commands": [
          {"id": "vision.follow", "phrases": ["دنبالم بیا", "دنبال من بیا"], "skill": "vision.follow"},
          {"id": "vision.follow.stop", "phrases": ["دیگه دنبالم نیا"], "skill": "vision.follow.stop"}
        ]
      }
    }
    ''');
    final registry = MichaelPluginRegistry()..register(manifest, enabled: true);

    final follow = MichaelCommandParser.parse('مایکل دنبالم بیا', pluginRegistry: registry);
    expect(follow?.type, MichaelCommandType.pluginSkill);
    expect(follow?.pluginCommandId, 'vision.follow');

    final stop = MichaelCommandParser.parse('مایکل دیگه دنبالم نیا', pluginRegistry: registry);
    expect(stop?.type, MichaelCommandType.pluginSkill);
    expect(stop?.pluginCommandId, 'vision.follow.stop');
  });

}
