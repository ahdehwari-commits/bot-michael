import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/robot_command_parser.dart';
void main(){group('Persian command parser',(){
 test('colloquial movement and stop',(){expect(MichaelCommandParser.parse('برو جلو')?.type,MichaelCommandType.moveForward);expect(MichaelCommandParser.parse('وایسا')?.type,MichaelCommandType.stop);expect(MichaelCommandParser.parse('نگه دار')?.type,MichaelCommandType.stop);});
 test('rotation targets',(){expect(MichaelCommandParser.parse('۴۵ درجه بچرخ')?.degrees,45);expect(MichaelCommandParser.parse('۹۰ درجه به راست بچرخ')?.degrees,90);expect(MichaelCommandParser.parse('نیم دور بچرخ')?.degrees,180);expect(MichaelCommandParser.parse('یه دور کامل بچرخ')?.degrees,360);});
 test('negated movement is not executed',(){expect(MichaelCommandParser.parse('نرو جلو'),isNull);expect(MichaelCommandParser.parse('نچرخ'),isNull);});
 test('person search and scene scan',(){expect(MichaelCommandParser.parse('دنبال من بگرد')?.type,MichaelCommandType.searchPerson);expect(MichaelCommandParser.parse('یه نفر پیدا کن')?.type,MichaelCommandType.searchPerson);expect(MichaelCommandParser.parse('محیط را بررسی کن')?.type,MichaelCommandType.identifyScene);expect(MichaelCommandParser.parse('اشیا را پیدا کن')?.type,MichaelCommandType.identifyScene);});
});}