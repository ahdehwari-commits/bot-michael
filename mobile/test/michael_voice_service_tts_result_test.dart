import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_voice_service.dart';

void main() {
  group('Voice pitch range', () {
    test('maps one octave down, neutral, and one octave up', () {
      expect(MichaelVoiceService.pitchMultiplierForSemitones(-12), 0.5);
      expect(MichaelVoiceService.pitchMultiplierForSemitones(0), 1.0);
      expect(MichaelVoiceService.pitchMultiplierForSemitones(12), 2.0);
    });

    test('clamps values outside the supported two-octave range', () {
      expect(MichaelVoiceService.pitchMultiplierForSemitones(-30), 0.5);
      expect(MichaelVoiceService.pitchMultiplierForSemitones(30), 2.0);
    });
  });

  group('Speech fallback order and fast local probes', () {
    test('tries Ganji first and stops immediately on success', () async {
      final probes = <String>[];
      final speech = <String>[];
      final result = await MichaelVoiceService.runSpeechFallbackSequence(
        isLocalVoiceInstalled: (id) async { probes.add(id); return true; },
        speakLocalVoice: (id) async { speech.add(id); },
        google: () async { speech.add('google'); },
        onFailure: (_, __) {},
      );
      expect(result, 'ganji');
      expect(probes.toSet(), {'ganji', 'amir', 'gyro'});
      expect(speech, ['ganji']);
    });

    test('skips missing Ganji and uses Amir before Gyro and Google', () async {
      final speech = <String>[];
      final result = await MichaelVoiceService.runSpeechFallbackSequence(
        isLocalVoiceInstalled: (id) async => id != 'ganji',
        speakLocalVoice: (id) async { speech.add(id); },
        google: () async { speech.add('google'); },
        onFailure: (_, __) {},
      );
      expect(result, 'amir');
      expect(speech, ['amir']);
    });

    test('tries Ganji, Amir, Gyro, then Google in exact order', () async {
      final speech = <String>[];
      final failures = <String>[];
      final result = await MichaelVoiceService.runSpeechFallbackSequence(
        isLocalVoiceInstalled: (_) async => true,
        speakLocalVoice: (id) async {
          speech.add(id);
          throw Exception('$id synthesis failed');
        },
        google: () async { speech.add('google'); },
        onFailure: (stage, _) => failures.add(stage),
      );
      expect(result, 'google');
      expect(speech, ['ganji', 'amir', 'gyro', 'google']);
      expect(failures, ['ganji', 'amir', 'gyro']);
    });

    test('returns text-only state when all four engines fail', () async {
      final speech = <String>[];
      final result = await MichaelVoiceService.runSpeechFallbackSequence(
        isLocalVoiceInstalled: (_) async => true,
        speakLocalVoice: (id) async {
          speech.add(id);
          throw Exception('$id failed');
        },
        google: () async {
          speech.add('google');
          throw Exception('Google failed');
        },
        onFailure: (_, __) {},
      );
      expect(result, 'none');
      expect(speech, ['ganji', 'amir', 'gyro', 'google']);
    });

    test('runs local availability probes concurrently', () async {
      final gate = Completer<void>();
      final started = <String>{};
      final task = MichaelVoiceService.runSpeechFallbackSequence(
        isLocalVoiceInstalled: (id) async {
          started.add(id);
          await gate.future;
          return false;
        },
        speakLocalVoice: (_) async {},
        google: () async {},
        onFailure: (_, __) {},
      );
      await Future<void>.delayed(Duration.zero);
      expect(started, {'ganji', 'amir', 'gyro'});
      gate.complete();
      expect(await task, 'google');
    });
  });

  group('Google TTS language result compatibility', () {
    test('accepts supported boolean result', () {
      expect(MichaelVoiceService.isUnsupportedLanguageResult(true), isFalse);
    });

    test('rejects unsupported boolean result', () {
      expect(MichaelVoiceService.isUnsupportedLanguageResult(false), isTrue);
    });

    test('preserves Android numeric status semantics', () {
      expect(MichaelVoiceService.isUnsupportedLanguageResult(-1), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult(-2), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult(0), isFalse);
      expect(MichaelVoiceService.isUnsupportedLanguageResult(1), isFalse);
    });

    test('recognizes textual unsupported statuses safely', () {
      expect(MichaelVoiceService.isUnsupportedLanguageResult('-1'), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult('false'), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult('unsupported'), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult('not supported'), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult('0'), isFalse);
      expect(MichaelVoiceService.isUnsupportedLanguageResult('true'), isFalse);
      expect(MichaelVoiceService.isUnsupportedLanguageResult(null), isFalse);
    });
  });
}
