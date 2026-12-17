import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_continuous_voice_service.dart';

void main() {
  group('Offline Balochi locale selection', () {
    test('prefers Southern Balochi (Makrani) locale', () {
      expect(
        MichaelContinuousVoiceService.findOfflineBalochiLocale(
          ['en-US', 'fa-IR', 'bal-PK', 'bcc-IR'],
        ),
        'bcc-IR',
      );
    });

    test('accepts generic Balochi when Southern Balochi is absent', () {
      expect(
        MichaelContinuousVoiceService.findOfflineBalochiLocale(
          ['en_US', 'fa_IR', 'bal-PK'],
        ),
        'bal-PK',
      );
    });

    test('does not mistake Persian, Arabic, or Urdu for Balochi', () {
      expect(
        MichaelContinuousVoiceService.findOfflineBalochiLocale(
          ['fa-IR', 'ar-SA', 'ur-PK', 'en-US'],
        ),
        isNull,
      );
    });

    test('ignores empty locale entries', () {
      expect(
        MichaelContinuousVoiceService.findOfflineBalochiLocale(
          ['', ' ', 'bcc', 'fa-IR'],
        ),
        'bcc',
      );
    });
  });
}
