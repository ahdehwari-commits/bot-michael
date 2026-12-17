import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_voice_service.dart';

void main() {
  group('Speech fallback order', () {
    test('uses local voice first and does not invoke fallbacks on success', () async {
      final calls = <String>[];
      final result = await MichaelVoiceService.runSpeechFallbackSequence(
        preferredLocal: () async { calls.add('local'); },
        google: () async { calls.add('google'); },
        amir: () async { calls.add('amir'); },
        onFailure: (_, __) {},
      );
      expect(result, 'local');
      expect(calls, ['local']);
    });

    test('tries Google after local failure, then Amir after Google failure', () async {
      final calls = <String>[];
      final failures = <String>[];
      final result = await MichaelVoiceService.runSpeechFallbackSequence(
        preferredLocal: () async {
          calls.add('local');
          throw Exception('Ganji unavailable');
        },
        google: () async {
          calls.add('google');
          throw Exception('Google synthesis -3');
        },
        amir: () async { calls.add('amir'); },
        onFailure: (stage, error) => failures.add('$stage: $error'),
      );
      expect(result, 'amir');
      expect(calls, ['local', 'google', 'amir']);
      expect(failures, hasLength(2));
      expect(failures.first, contains('local'));
      expect(failures.last, contains('google'));
    });

    test('keeps text path available when every voice fails', () async {
      final calls = <String>[];
      final result = await MichaelVoiceService.runSpeechFallbackSequence(
        preferredLocal: () async { calls.add('local'); throw Exception('Ganji'); },
        google: () async { calls.add('google'); throw Exception('Google -3'); },
        amir: () async { calls.add('amir'); throw Exception('Amir missing'); },
        onFailure: (_, __) {},
      );
      expect(result, 'none');
      expect(calls, ['local', 'google', 'amir']);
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
