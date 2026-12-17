import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';
import 'package:michael_mobile/plugins/michael_plugin_registry.dart';
import 'package:michael_mobile/plugins/michael_plugin_home_card.dart';

void main() {
  test('rejects dashboard bindings to undeclared plugin settings', () async {
    final manifestFile = File('../examples/plugins/footballer/manifest.json');
    final source = await manifestFile.readAsString();
    final invalid = source.replaceFirst(
      '"settingId": "training.level"',
      '"settingId": "other.plugin.setting"',
    );
    expect(
      () => MichaelPluginManifest.decode(invalid),
      throwsFormatException,
    );
  });

  test('rejects progress components bound to non-numeric settings', () async {
    final manifestFile = File('../examples/plugins/footballer/manifest.json');
    final source = await manifestFile.readAsString();
    final invalid = source.replaceFirst(
      '"type": "badge",\n            "settingId": "training.level"',
      '"type": "progress",\n            "settingId": "training.level",\n            "label": "Progress",\n            "maxValue": 100',
    );
    expect(() => MichaelPluginManifest.decode(invalid), throwsFormatException);
  });

  testWidgets('renders plugin-defined dashboard and routes declared UI actions', (tester) async {
    // Keep file I/O and manifest parsing in the non-widget tests above/below.
    // The widget test uses an equivalent in-memory contribution so Flutter's
    // fake-async widget binding never waits on dart:io.
    const contribution = MichaelPluginHomeContribution(
      id: 'training.summary',
      kind: 'summary',
      title: 'تمرین فوتبال',
      source: 'org.michael.plugins.footballer',
      description: 'قابل شخصی‌سازی',
      icon: 'sports_soccer',
      actionLabel: 'اجرا در مایکل',
      components: <MichaelPluginHomeComponent>[
        MichaelPluginHomeComponent(
          type: 'badge',
          settingId: 'training.level',
        ),
        MichaelPluginHomeComponent(
          type: 'metric',
          label: 'سطح تمرین',
          settingId: 'training.level',
        ),
        MichaelPluginHomeComponent(
          type: 'button',
          label: 'به‌روزرسانی خلاصه',
          actionId: 'training.summary.refresh',
        ),
      ],
    );
    String? selectedAction;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MichaelPluginHomeCard(
          pluginName: 'مربی فوتبالیست',
          contribution: contribution,
          settings: const {'training.level': 'مبتدی'},
          onAction: (actionId) => selectedAction = actionId,
        ),
      ),
    ));

    expect(find.text('تمرین فوتبال'), findsOneWidget);
    expect(find.text('قابل شخصی‌سازی'), findsOneWidget);
    expect(find.text('مبتدی'), findsNWidgets(2));

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNotNull);
    button.onPressed!.call();
    expect(selectedAction, 'training.summary.refresh');
  });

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
    expect(manifest.homeContributions.single.components, hasLength(6));
    expect(
      manifest.homeContributions.single.components[1].settingId,
      'training.level',
    );
    expect(
      manifest.homeContributions.single.components.last.actionId,
      'training.summary.refresh',
    );
    expect(manifest.settingsContributions, hasLength(2));
    final levelSetting = manifest.settingsContributions
        .singleWhere((item) => item.id == 'training.level');
    expect(levelSetting.kind, 'select');
    expect(levelSetting.options, containsAll(<String>['مبتدی', 'متوسط', 'پیشرفته']));
    final cameraSetting = manifest.settingsContributions
        .singleWhere((item) => item.id == 'training.cameraConsent');
    expect(cameraSetting.kind, 'toggle');
    expect(cameraSetting.defaultValue, isFalse);

    expect(manifest.hardware.requiredCapabilities, isEmpty);
    expect(
      manifest.hardware.optionalCapabilities,
      containsAll(<String>['camera.capture', 'sensors.gyroscope']),
    );

    final registry = MichaelPluginRegistry(
      hostVersion: '0.3.0',
      hostApiVersion: '1.2.0',
      platform: 'android',
    );
    registry.register(manifest);
    expect(registry.resolveCommand('تمرین فوتبال را شروع کن'), isNull);
    expect(registry.resolveCommand('شروع مسابقه'), isNull);
    expect(registry.resolveCommand('فوتبالیست شو'), isNull);

    registry.setEnabled(manifest.id, true);
    expect(registry.resolveCommand('شروع مسابقه')?.commandId, 'match.start');
    expect(registry.resolveCommand('فوتبالیست شو')?.commandId, 'match.start');
    expect(
      registry.resolveCommand('لطفا تمرین فوتبال را شروع کن')?.skill,
      'footballer.training.start',
    );
    expect(registry.homeContributions.single.id, 'training.summary');
  });
}
