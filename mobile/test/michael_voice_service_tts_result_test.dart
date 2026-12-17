import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_voice_service.dart';

void main() {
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
