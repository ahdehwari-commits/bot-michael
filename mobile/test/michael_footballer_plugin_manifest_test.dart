import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';
import 'package:michael_mobile/plugins/michael_plugin_registry.dart';

void main() {
  test('Footballer player plugin manifest registers match and coach commands', () async {
    final manifestFile = File('../examples/plugins/footballer/manifest.json');
    expect(manifestFile.existsSync(), isTrue);

    final manifest = MichaelPluginManifest.decode(
      await manifestFile.readAsString(),
    );

    expect(manifest.id, 'org.michael.plugins.footballer');
    expect(manifest.name, 'ربات فوتبالیست مایکل');
    expect(manifest.version, '0.2.0');
    expect(manifest.permissions, contains('camera.frames.read'));
    expect(manifest.commands.length, 36);
    expect(manifest.hardware.requiredCapabilities, isEmpty);
    expect(
      manifest.hardware.optionalCapabilities,
      containsAll(<String>[
        'bluetooth.scan',
        'bluetooth.connect',
        'robot.motion.request',
        'camera.capture',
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
    expect(registry.resolveCommand('کانکت روبو فوتبال')?.skill, 'footballer.connect');
    expect(
      registry.resolveCommand('لطفا فوتبالیست جلو برو')?.skill,
      'footballer.forward',
    );
    expect(
      registry.resolveCommand('ربات فوتبالیست بایست')?.skill,
      'footballer.stop',
    );
    expect(
      registry.resolveCommand('لباس تیم خودی آبی است')?.skill,
      'footballer.match.color.own.blue',
    );
    expect(
      registry.resolveCommand('لباس حریف قرمز است')?.skill,
      'footballer.match.color.opponent.red',
    );
    expect(
      registry.resolveCommand('دستور حمله بده')?.skill,
      'footballer.coach.attack',
    );
    expect(
      registry.resolveCommand('مسابقه فوتبالی جدید را شروع کن')?.skill,
      'footballer.match.start',
    );
  });
}
