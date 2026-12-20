import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/plugins/michael_provider_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('seeds the existing Universal runtime defaults per provider', () async {
    final manager = MichaelProviderPreferences();
    await manager.initialize();

    final chat = manager.forCapability(MichaelProviderCapability.chat).single;
    expect(chat.id, 'michael.chat.legacy_api');
    expect(chat.responseTimeoutMs, 35000);
    expect(chat.enabled, isFalse);

    final stt = manager.forCapability(MichaelProviderCapability.speechToText);
    expect(stt.first.listenDurationMs, 50000);
    expect(stt.first.pauseDurationMs, 3000);
    expect(stt.last.responseTimeoutMs, 45000);

    final tts = manager.forCapability(MichaelProviderCapability.textToSpeech);
    expect(tts.map((p) => p.id).toList(), [
      'michael.tts.ganji',
      'michael.tts.amir',
      'michael.tts.gyro',
      'michael.tts.google_device',
      'michael.tts.legacy_cloud',
    ]);
    expect(tts.first.availabilityTimeoutMs, 250);
    expect(tts[3].startupTimeoutMs, 4000);
    expect(tts.last.responseTimeoutMs, 25000);
  });

  test('persists user edits and does not overwrite them on reinitialize', () async {
    final first = MichaelProviderPreferences();
    await first.initialize();
    final ganji = first.profiles.singleWhere((p) => p.id == 'michael.tts.ganji');
    await first.update(ganji.copyWith(priority: 3, responseTimeoutMs: 120000));

    final second = MichaelProviderPreferences();
    await second.initialize();
    final restored = second.profiles.singleWhere((p) => p.id == 'michael.tts.ganji');
    expect(restored.priority, 3);
    expect(restored.responseTimeoutMs, 120000);
  });

  test('plugin provider receives a free priority and cannot replace an existing ID', () async {
    final manager = MichaelProviderPreferences();
    await manager.initialize();
    final provider = MichaelProviderProfile(
      id: 'plugin.local.llm',
      displayName: 'Plugin local model',
      capability: MichaelProviderCapability.chat,
      priority: 999,
      enabled: true,
      responseTimeoutMs: 80000,
      ownerPluginId: 'local-model-plugin',
    );

    expect(await manager.registerFromPlugin(provider), isTrue);
    expect(manager.profiles.singleWhere((p) => p.id == provider.id).priority, 2);
    expect(await manager.registerFromPlugin(provider), isFalse);
  });

  test('plugin cannot edit or remove another provider', () async {
    final manager = MichaelProviderPreferences();
    await manager.initialize();
    final ganji = manager.profiles.singleWhere((p) => p.id == 'michael.tts.ganji');
    final forged = MichaelProviderProfile(
      id: ganji.id,
      displayName: ganji.displayName,
      capability: ganji.capability,
      priority: 2,
      enabled: ganji.enabled,
      responseTimeoutMs: ganji.responseTimeoutMs,
      availabilityTimeoutMs: ganji.availabilityTimeoutMs,
      listenDurationMs: ganji.listenDurationMs,
      pauseDurationMs: ganji.pauseDurationMs,
      startupTimeoutMs: ganji.startupTimeoutMs,
      ownerPluginId: 'unrelated-plugin',
    );
    await expectLater(manager.update(forged), throwsA(isA<StateError>()));
    await manager.unregisterPlugin('unrelated-plugin');
    expect(manager.profiles.any((p) => p.id == ganji.id), isTrue);
  });

  test('arrow moves persist and renumber only the selected capability', () async {
    final manager = MichaelProviderPreferences();
    await manager.initialize();
    await manager.moveProvider('michael.tts.amir', -1);
    expect(manager.forCapability(MichaelProviderCapability.textToSpeech).first.id,
        'michael.tts.amir');
    await manager.moveProvider('michael.tts.amir', -1); // boundary: no change
    await manager.moveProvider('michael.tts.ganji', 1);
    final restored = MichaelProviderPreferences();
    await restored.initialize();
    final tts = restored.forCapability(MichaelProviderCapability.textToSpeech);
    expect(tts.map((p) => p.id).take(3).toList(),
        ['michael.tts.amir', 'michael.tts.gyro', 'michael.tts.ganji']);
    expect(tts.map((p) => p.priority).toList(), [1, 2, 3, 4, 5]);
    expect(restored.forCapability(MichaelProviderCapability.chat).single.priority, 1);
  });

  test('clearing optional timeout values persists null instead of retaining old values', () async {
    final manager = MichaelProviderPreferences();
    await manager.initialize();
    final ganji = manager.profiles.singleWhere((p) => p.id == 'michael.tts.ganji');
    await manager.update(ganji.copyWith(availabilityTimeoutMs: null));
    final restored = MichaelProviderPreferences();
    await restored.initialize();
    expect(restored.profiles.singleWhere((p) => p.id == ganji.id).availabilityTimeoutMs, isNull);
  });

  test('concurrent initialization shares one stable load operation', () async {
    final manager = MichaelProviderPreferences();
    await Future.wait(List.generate(8, (_) => manager.initialize()));
    expect(manager.profiles.map((p) => p.id).toSet().length, manager.profiles.length);
    expect(manager.forCapability(MichaelProviderCapability.textToSpeech).length, 5);
  });

  test('editing a numeric priority reorders the list without duplicate ranks', () async {
    final manager = MichaelProviderPreferences();
    await manager.initialize();
    final ganji = manager.profiles.singleWhere((p) => p.id == 'michael.tts.ganji');
    await manager.update(ganji.copyWith(priority: 4));
    final priorities = manager.forCapability(MichaelProviderCapability.textToSpeech)
        .map((p) => p.priority).toList();
    expect(priorities, [1, 2, 3, 4, 5]);
    expect(manager.forCapability(MichaelProviderCapability.textToSpeech)[3].id,
        'michael.tts.ganji');
  });

}
