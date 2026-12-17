import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_js_runtime.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

MichaelPluginManifest _manifest() => MichaelPluginManifest.decode('''
{
  "schemaVersion": 1,
  "id": "com.michael.test.runtime",
  "name": "Runtime test",
  "version": "1.0.0",
  "publisher": {"id": "org.michael.test", "keyId": "runtime-test"},
  "host": {"minVersion": "0.3.0"},
  "platforms": {"android": {"support": "full"}},
  "api": {"min": "1.0.0", "max": "1.x"},
  "entrypoint": "runtime/main.js",
  "permissions": [],
  "contributions": {}
}
''');

final mobileRuntimeOnly =
    (!Platform.isAndroid && !Platform.isIOS)
        ? 'Linux CI runner has not built or loaded the QuickJS desktop shared library'
        : null;

void main() {
  late Directory root;
  late Directory runtimeDirectory;
  late MichaelPluginJsRuntime runtime;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('michael-js-runtime-');
    runtimeDirectory = Directory('${root.path}/runtime');
    await runtimeDirectory.create(recursive: true);
    runtime = MichaelPluginJsRuntime();
  });

  tearDown(() async {
    await runtime.dispose();
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<void> writeScript(String source) async {
    await File('${runtimeDirectory.path}/main.js').writeAsString(source);
  }

  test(
    'loads plugin and invokes JSON command handler',
    () async {
      await writeScript('''
        globalThis.MichaelPlugin = Object.freeze({
          onCommand(input) {
            return {message: 'تمرین آغاز شد', command: input.commandId};
          }
        });
      ''');
      await runtime.load(manifest: _manifest(), packageDirectory: root);
      final result = runtime.invokeCommand(
        'coach.start',
        const {'locale': 'fa-IR'},
      );
      expect(result?['message'], 'تمرین آغاز شد');
      expect(result?['command'], 'coach.start');
    },
    skip: mobileRuntimeOnly,
  );

  test(
    'rejects script without MichaelPlugin registration',
    () async {
      await writeScript('globalThis.otherPlugin = {};');
      await expectLater(
        runtime.load(manifest: _manifest(), packageDirectory: root),
        throwsA(anything),
      );
      expect(runtime.isLoaded, isFalse);
    },
    skip: mobileRuntimeOnly,
  );

  test('rejects scripts exceeding the byte limit', () async {
    await writeScript('a' * (MichaelPluginJsRuntime.maxScriptBytes + 1));
    await expectLater(
      runtime.load(manifest: _manifest(), packageDirectory: root),
      throwsFormatException,
    );
  });

  test(
    'rejects oversized JSON input before evaluation',
    () async {
      await writeScript(
        'globalThis.MichaelPlugin = {onCommand: () => ({message: "ok"})};',
      );
      await runtime.load(manifest: _manifest(), packageDirectory: root);
      expect(
        () => runtime.invokeCommand(
          'coach.start',
          {'payload': 'x' * (MichaelPluginJsRuntime.maxInputBytes + 1)},
        ),
        throwsFormatException,
      );
    },
    skip: mobileRuntimeOnly,
  );

  test(
    'rejects non-object plugin return values',
    () async {
      await writeScript(
        'globalThis.MichaelPlugin = {onCommand: () => "not-an-object"};',
      );
      await runtime.load(manifest: _manifest(), packageDirectory: root);
      expect(
        () => runtime.invokeCommand('coach.start', const {}),
        throwsFormatException,
      );
    },
    skip: mobileRuntimeOnly,
  );

  test(
    'rejects oversized JSON output',
    () async {
      await writeScript(
        'globalThis.MichaelPlugin = {onCommand: () => ({message: "x".repeat(40000)})};',
      );
      await runtime.load(manifest: _manifest(), packageDirectory: root);
      expect(
        () => runtime.invokeCommand('coach.start', const {}),
        throwsFormatException,
      );
    },
    skip: mobileRuntimeOnly,
  );
  test('invokes optional plugin context callback', () async {
    await writeScript('''
      globalThis.MichaelPlugin = {
        onCommand: () => ({message: 'ok'}),
        onContext: input => ({context: 'راهنمای فوتبال: ' + input.message})
      };
    ''');
    await runtime.load(manifest: _manifest(), packageDirectory: root);
    final result = runtime.invokeContext('تمرین فوتبال');
    expect(result?['context'], 'راهنمای فوتبال: تمرین فوتبال');
  }, skip: mobileRuntimeOnly);

  test('invokes plugin-owned settings callback with validated JSON value', () async {
    await writeScript('''
      globalThis.MichaelPlugin = {
        onSettingChanged(input) {
          if (input.settingId !== 'training.level' ||
              !['مبتدی', 'متوسط', 'پیشرفته'].includes(input.value)) {
            return {accepted: false, message: 'invalid setting'};
          }
          return {accepted: true, value: input.value, message: 'saved'};
        }
      };
    ''');
    await runtime.load(manifest: _manifest(), packageDirectory: root);
    final accepted = runtime.invokeSettingChanged(
      settingId: 'training.level',
      value: 'پیشرفته',
      settings: const {'training.level': 'پیشرفته', 'training.cameraConsent': true},
    );
    expect(accepted?['accepted'], isTrue);
    expect(accepted?['value'], 'پیشرفته');
    expect((accepted?['settings'] as Map)['training.cameraConsent'], isTrue);
    final rejected = runtime.invokeSettingChanged(
      settingId: 'training.level',
      value: 'unknown',
    );
    expect(rejected?['accepted'], isFalse);
  }, skip: mobileRuntimeOnly);

  test('invokes declared home contribution callback through the host', () async {
    await writeScript('''
      globalThis.MichaelPlugin = {
        onHomeAction(input) {
          return {message: input.contributionId + '|' + input.source + '|' + input.actionId};
        }
      };
    ''');
    await runtime.load(manifest: _manifest(), packageDirectory: root);
    final result = runtime.invokeHomeAction(
      contributionId: 'training.summary',
      source: 'footballer.training.summary',
      actionId: 'training.summary.refresh',
    );
    expect(
      result?['message'],
      'training.summary|footballer.training.summary|training.summary.refresh',
    );
  }, skip: mobileRuntimeOnly);

  test('invokes signed plugin upgrade migration callback', () async {
    await writeScript('''
      globalThis.MichaelPlugin = {
        onUpgrade(input) {
          if (input.fromVersion !== '1.0.0' || input.toVersion !== '2.0.0') {
            throw new Error('wrong version transition');
          }
          return {
            settings: { 'training.level': 'پیشرفته' },
            conversationState: { step: 'review', migrated: true }
          };
        }
      };
    ''');
    await runtime.load(manifest: _manifest(), packageDirectory: root);
    final result = runtime.invokeUpgrade(
      fromVersion: '1.0.0',
      toVersion: '2.0.0',
      settings: const {'training.level': 'متوسط'},
      conversationState: const {'step': 'setup'},
    );
    expect((result?['settings'] as Map)['training.level'], 'پیشرفته');
    expect((result?['conversationState'] as Map)['migrated'], isTrue);
  }, skip: mobileRuntimeOnly);

  test('invokes plugin-owned conversation callback with host state', () async {
    await writeScript('''
      globalThis.MichaelPlugin = {
        onCommand: () => ({message: 'شروع', conversation: {active: true, state: {step: 1}}}),
        onConversationMessage(input) {
          return {message: input.message, conversation: {active: true, state: {step: input.state.step + 1}}};
        }
      };
    ''');
    await runtime.load(manifest: _manifest(), packageDirectory: root);
    final result = runtime.invokeConversationMessage('تیم آبی', const {'step': 1});
    expect(result?['message'], 'تیم آبی');
    expect((result?['conversation'] as Map)['state']['step'], 2);
  }, skip: mobileRuntimeOnly);

}
