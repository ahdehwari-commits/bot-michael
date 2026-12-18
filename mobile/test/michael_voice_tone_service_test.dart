import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:michael_mobile/services/michael_voice_tone_service.dart';

Uint8List _wav({int sampleRate = 22050, int channels = 1}) {
  final bytes = Uint8List(48);
  final data = ByteData.sublistView(bytes);
  void tag(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      bytes[offset + i] = value.codeUnitAt(i);
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 40, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * channels * 2, Endian.little);
  data.setUint16(32, channels * 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, 4, Endian.little);
  data.setInt16(44, 1200, Endian.little);
  data.setInt16(46, -1200, Endian.little);
  return bytes;
}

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

  test('reads Sherpa WAV sample rate instead of assuming 48 kHz', () {
    final info = MichaelVoiceToneService.inspectWavFormat(_wav());
    expect(info.sampleRate, 22050);
    expect(info.channels, 1);
    expect(info.bitsPerSample, 16);
    expect(info.audioFormat, 1);
  });

  test('reads multichannel WAV metadata for mono downmix processing', () {
    final info = MichaelVoiceToneService.inspectWavFormat(
      _wav(sampleRate: 24000, channels: 2),
    );
    expect(info.sampleRate, 24000);
    expect(info.channels, 2);
  });

  test('rejects truncated WAV files', () {
    expect(
      () => MichaelVoiceToneService.inspectWavFormat(Uint8List(12)),
      throwsFormatException,
    );
  });

  test('returns identical bytes without loading native DSP when disabled', () async {
    final service = MichaelVoiceToneService();
    await service.initialize();
    final bytes = Uint8List.fromList(List<int>.generate(64, (i) => i));
    final result = await service.processWavBytes(bytes);
    expect(identical(result, bytes), isTrue);
  });
}
