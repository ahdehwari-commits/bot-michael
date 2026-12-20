import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/services/michael_voice_tone_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('voice tone defaults to unchanged speech and disabled processing', () async {
    final settings = await MichaelVoiceTonePreferences().load();
    expect(settings.enabled, isFalse);
    expect(settings.semitones, 0);
    expect(settings.preserveFormants, isTrue);
  });

  test('voice tone settings persist across preference instances', () async {
    final first = MichaelVoiceTonePreferences();
    await first.save(
      enabled: true,
      semitones: -4.5,
      preserveFormants: false,
    );

    final restored = await MichaelVoiceTonePreferences().load();
    expect(restored.enabled, isTrue);
    expect(restored.semitones, -4.5);
    expect(restored.preserveFormants, isFalse);
  });

  test('pitch shift is safely clamped to plus or minus twelve semitones', () {
    expect(MichaelVoiceTonePreferences.normalizeSemitones(20), 12);
    expect(MichaelVoiceTonePreferences.normalizeSemitones(-20), -12);
    expect(MichaelVoiceTonePreferences.normalizeSemitones(double.nan), 0);
    expect(MichaelVoiceTonePreferences.normalizeSemitones(double.infinity), 0);
  });

  test('zero semitones preserves the natural voice even when enabled', () async {
    final settings = await MichaelVoiceTonePreferences().save(
      enabled: true,
      semitones: 0,
      preserveFormants: true,
    );
    expect(settings.enabled, isTrue);
    expect(settings.semitones, 0);
  });
}
