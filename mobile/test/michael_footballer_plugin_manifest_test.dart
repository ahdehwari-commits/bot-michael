import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';
import 'package:michael_mobile/plugins/michael_plugin_registry.dart';

void main() {
  test('Footballer player plugin manifest parses and registers commands', () async {
    final manifestFile = File('../examples/plugins/footballer/manifest.json');
    expect(manifestFile.existsSync(), isTrue);

    final manifest = MichaelPluginManifest.decode(
      await manifestFile.readAsString(),
    );

    expect(manifest.id, 'org.michael.plugins.footballer');
    expect(manifest.name, 'ربات فوتبالیست مایکل');
    expect(manifest.commands, hasLength(7));
    expect(manifest.hardware.requiredCapabilities, isEmpty);
    expect(
      manifest.hardware.optionalCapabilities,
      containsAll(<String>[
        'bluetooth.scan',
        'bluetooth.connect',
        'robot.motion.request',
      ]),
    );

    final registry = MichaelPluginRegistry(
      hostVersion: '0.3.0',
      hostApiVersion: '1.0.0',
      platform: 'android',
    );
    registry.register(manifest);
    expect(registry.resolveCommand('فوتبالیست جلو برو'), isNull);

    registry.setEnabled(manifest.id, true);
    expect(
      registry.resolveCommand('لطفا فوتبالیست جلو برو')?.skill,
      'footballer.forward',
    );
    expect(
      registry.resolveCommand('ربات فوتبالیست توقف')?.skill,
      'footballer.stop',
    );
  });
}
