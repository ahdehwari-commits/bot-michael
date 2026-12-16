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
}
