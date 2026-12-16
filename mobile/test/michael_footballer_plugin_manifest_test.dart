import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';
import 'package:michael_mobile/plugins/michael_plugin_registry.dart';

void main() {
  test('Footballer Coach example manifest parses and registers safely', () async {
    final manifestFile = File('../examples/plugins/footballer/manifest.json');
    expect(manifestFile.existsSync(), isTrue);

    final manifest = MichaelPluginManifest.decode(
      await manifestFile.readAsString(),
    );

    expect(manifest.id, 'org.michael.plugins.footballer');
    expect(manifest.name, 'مربی فوتبالیست');
    expect(manifest.commands, hasLength(3));
    expect(manifest.contextContributions.single.id, 'footballer.expert-context');
    expect(manifest.homeContributions.single.id, 'training.summary');
    expect(manifest.homeContributions.single.icon, 'sports_soccer');
    expect(manifest.homeContributions.single.components, hasLength(4));
    expect(
      manifest.homeContributions.single.components.last.actionId,
      'training.summary',
    );
    expect(manifest.settingsContributions, hasLength(2));
    final levelSetting = manifest.settingsContributions
        .singleWhere((item) => item.id == 'training.level');
    expect(levelSetting.kind, 'select');
    expect(levelSetting.options, containsAll(<String>['مبتدی', 'متوسط', 'پیشرفته']));
    final cameraSetting = manifest.settingsContributions
        .singleWhere((item) => item.id == 'training.cameraConsent');
    expect(cameraSetting.kind, 'toggle');

    expect(manifest.hardware.requiredCapabilities, isEmpty);
    expect(
      manifest.hardware.optionalCapabilities,
      containsAll(<String>['camera.capture', 'sensors.gyroscope']),
    );

    final registry = MichaelPluginRegistry(
      hostVersion: '0.3.0',
      hostApiVersion: '1.1.0',
      platform: 'android',
    );
    registry.register(manifest);
    expect(registry.resolveCommand('تمرین فوتبال را شروع کن'), isNull);
    expect(registry.resolveCommand('شروع مسابقه'), isNull);

    registry.setEnabled(manifest.id, true);
    expect(registry.resolveCommand('شروع مسابقه')?.commandId, 'match.start');
    expect(
      registry.resolveCommand('لطفا تمرین فوتبال را شروع کن')?.skill,
      'footballer.training.start',
    );
    expect(registry.homeContributions.single.id, 'training.summary');
  });
}
