import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:michael_mobile/services/michael_voice_tone_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('defaults to disabled neutral voice tone', () async {
    final service = MichaelVoiceToneService();
    await service.initialize();
    expect(service.enabled, isFalse);
    expect(service.semitones, 0);
    expect(service.formantPreserve, isTrue);
    expect(service.shouldProcess, isFalse);
  });

  test('persists settings and clamps pitch to twelve semitones', () async {
    final service = MichaelVoiceToneService();
    await service.initialize();
    await service.update(enabled: true, semitones: 18, formantPreserve: false);

    final restored = MichaelVoiceToneService();
    await restored.initialize();
    expect(restored.enabled, isTrue);
    expect(restored.semitones, 12);
    expect(restored.formantPreserve, isFalse);
    expect(restored.shouldProcess, isTrue);
  });

  test('returns identical bytes without loading native DSP when disabled', () async {
    final service = MichaelVoiceToneService();
    await service.initialize();
    final bytes = Uint8List.fromList(List<int>.generate(64, (i) => i));
    final result = await service.processWavBytes(bytes);
    expect(identical(result, bytes), isTrue);
  });
}
