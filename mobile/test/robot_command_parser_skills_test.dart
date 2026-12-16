import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/robot_command_parser.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';
import 'package:michael_mobile/plugins/michael_plugin_registry.dart';

void main() {
  test('Persian spoken command starts line tracking', () {
    expect(MichaelCommandParser.parse('مایکل خط رو دنبال کن')?.type,
        MichaelCommandType.followLine);
    expect(MichaelCommandParser.parse('دنبال خط برو')?.type,
        MichaelCommandType.followLine);
  });

  test('football activation belongs to the enabled footballer plugin', () async {
    expect(MichaelCommandParser.parse('مایکل فوتبالیست شو'), isNull);
    final source = await File('../examples/plugins/footballer/manifest.json').readAsString();
    final manifest = MichaelPluginManifest.decode(source);
    final registry = MichaelPluginRegistry(
      hostVersion: '0.3.0',
      hostApiVersion: '1.2.0',
      platform: 'android',
    )..register(manifest, enabled: true);
    final command = MichaelCommandParser.parse(
      'مایکل فوتبالیست شو',
      pluginRegistry: registry,
    );
    expect(command?.type, MichaelCommandType.pluginSkill);
    expect(command?.pluginId, manifest.id);
    expect(command?.pluginCommandId, 'match.start');
    // Live ball-following is not advertised until the plugin implements it.
    expect(MichaelCommandParser.parse('توپ رو دنبال کن', pluginRegistry: registry), isNull);
  });

  test('stop command retains priority', () {
    expect(MichaelCommandParser.parse('مایکل وایسا')?.type,
        MichaelCommandType.stop);
  });
}
