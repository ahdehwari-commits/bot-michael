import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/robot_command_parser.dart';

void main() {
  group('Persian command parser', () {
    test('colloquial movement and stop', () {
      expect(MichaelCommandParser.parse('برو جلو')?.type, MichaelCommandType.moveForward);
      expect(MichaelCommandParser.parse('مایکل برو جلو')?.type, MichaelCommandType.moveForward);
      expect(MichaelCommandParser.parse('یه کم برو عقب')?.type, MichaelCommandType.moveBackward);
      expect(MichaelCommandParser.parse('به چپ')?.type, MichaelCommandType.turnLeft);
      expect(MichaelCommandParser.parse('به راست')?.type, MichaelCommandType.turnRight);
      expect(MichaelCommandParser.parse('بازو را بالا ببر')?.type, MichaelCommandType.armUp);
      expect(MichaelCommandParser.parse('وایسا')?.type, MichaelCommandType.stop);
      expect(MichaelCommandParser.parse('وایستا')?.type, MichaelCommandType.stop);
      expect(MichaelCommandParser.parse('نگه دار')?.type, MichaelCommandType.stop);
    });

    test('rotation targets', () {
      expect(MichaelCommandParser.parse('۴۵ درجه بچرخ')?.degrees, 45);
      expect(MichaelCommandParser.parse('۹۰ درجه به راست بچرخ')?.degrees, 90);
      expect(MichaelCommandParser.parse('نیم دور بچرخ')?.degrees, 180);
      expect(MichaelCommandParser.parse('یه دور کامل بچرخ')?.degrees, 360);
      expect(MichaelCommandParser.parse('مایکل بچرخ سمت چپ')?.type, MichaelCommandType.rotate);
    });

    test('negated movement is not executed', () {
      expect(MichaelCommandParser.parse('نرو جلو'), isNull);
      expect(MichaelCommandParser.parse('نچرخ'), isNull);
      expect(MichaelCommandParser.parse('به چپ نرو'), isNull);
      expect(MichaelCommandParser.parse('بازو را بالا نبر'), isNull);
      expect(MichaelCommandParser.parse('نمی‌خوام بچرخی'), isNull);
    });

    test('ordinary questions do not trigger movement', () {
      expect(MichaelCommandParser.parse('سمت چپ چیست؟'), isNull);
      expect(MichaelCommandParser.parse('جلوتر چه می‌بینی؟'), isNull);
      expect(MichaelCommandParser.parse('در تصویر یک ماشین در سمت راست است'), isNull);
    });

    test('stop has priority', () {
      expect(MichaelCommandParser.parse('برو جلو و بعد وایسا')?.type, MichaelCommandType.stop);
    });

    test('football mode command', () {
      expect(MichaelCommandParser.parse('حالت فوتبال')?.type,
          MichaelCommandType.footballMode);
      expect(MichaelCommandParser.parse('مایکل فوتبال بازی کن')?.type,
          MichaelCommandType.footballMode);
    });

    test('person search and scene scan', () {
      expect(MichaelCommandParser.parse('دنبال من بگرد')?.type, MichaelCommandType.searchPerson);
      expect(MichaelCommandParser.parse('یه نفر پیدا کن')?.type, MichaelCommandType.searchPerson);
      expect(MichaelCommandParser.parse('محیط را بررسی کن')?.type, MichaelCommandType.identifyScene);
      expect(MichaelCommandParser.parse('اشیا را پیدا کن')?.type, MichaelCommandType.identifyScene);
    });
  });
}
