import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/services/michael_voice_tone_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('voice tone defaults to unchanged speech and disabled processing', () async {
    final service = MichaelVoiceToneService();
    await service.initialize();

    expect(service.enabled, isFalse);
    expect(service.semitones, 0);
    expect(service.preserveFormants, isTrue);
    expect(service.hasEffect, isFalse);
  });

  test('voice tone settings persist across service instances', () async {
    final first = MichaelVoiceToneService();
    await first.update(
      enabled: true,
      semitones: -4.5,
      preserveFormants: false,
    );

    final second = MichaelVoiceToneService();
    await second.initialize();
    expect(second.enabled, isTrue);
    expect(second.semitones, -4.5);
    expect(second.preserveFormants, isFalse);
    expect(second.hasEffect, isTrue);
  });

  test('pitch shift is safely clamped to plus or minus twelve semitones', () {
    expect(MichaelVoiceToneService.normalizeSemitones(20), 12);
    expect(MichaelVoiceToneService.normalizeSemitones(-20), -12);
    expect(MichaelVoiceToneService.normalizeSemitones(double.nan), 0);
    expect(MichaelVoiceToneService.normalizeSemitones(double.infinity), 0);
  });

  test('zero semitone setting keeps the original voice even when enabled', () async {
    final service = MichaelVoiceToneService();
    await service.update(
      enabled: true,
      semitones: 0,
      preserveFormants: true,
    );
    expect(service.hasEffect, isFalse);
  });
}
