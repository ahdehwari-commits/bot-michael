import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_voice_service.dart';

void main() {
  group('TTS language result compatibility', () {
    test('handles numeric Android plugin status values', () {
      expect(MichaelVoiceService.isUnsupportedLanguageResult(-1), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult(0), isFalse);
      expect(MichaelVoiceService.isUnsupportedLanguageResult(1), isFalse);
    });

    test('handles boolean platform-channel results without bool < int errors', () {
      expect(MichaelVoiceService.isUnsupportedLanguageResult(false), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult(true), isFalse);
    });

    test('handles textual unsupported status values', () {
      expect(MichaelVoiceService.isUnsupportedLanguageResult('unsupported'), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult('not supported'), isTrue);
      expect(MichaelVoiceService.isUnsupportedLanguageResult('available'), isFalse);
    });
  });
}
