import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_memory_service.dart';

void main() {
  group('MichaelMemoryService.extractInstruction', () {
    test('does not treat a greeting or self-introduction as a memory command', () {
      expect(
        MichaelMemoryService.extractInstruction('سلام، خودت رو معرفی کن'),
        isNull,
      );
    });

    test('recognizes an explicit remember instruction', () {
      expect(
        MichaelMemoryService.extractInstruction('به خاطر بسپار من مهندس عمران هستم'),
        'من مهندس عمران هستم',
      );
    });

    test('recognizes an explicit save instruction', () {
      expect(
        MichaelMemoryService.extractInstruction('یادت باشه اسم ربات مایکل است'),
        'اسم ربات مایکل است',
      );
    });
  });
}
