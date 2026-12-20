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
    expect(() => manager.update(ganji.copyWith(priority: 2)),
        throwsA(isA<StateError>()));
    await manager.unregisterPlugin('unrelated-plugin');
    expect(manager.profiles.any((p) => p.id == ganji.id), isTrue);
  });
}
