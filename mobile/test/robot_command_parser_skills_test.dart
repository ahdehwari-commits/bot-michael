import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/robot_command_parser.dart';

void main() {
  test('Persian spoken command starts line tracking', () {
    expect(MichaelCommandParser.parse('مایکل خط رو دنبال کن')?.type,
        MichaelCommandType.followLine);
    expect(MichaelCommandParser.parse('دنبال خط برو')?.type,
        MichaelCommandType.followLine);
  });

  test('Persian spoken command starts football ball tracking', () {
    expect(MichaelCommandParser.parse('مایکل فوتبالیست شو')?.type,
        MichaelCommandType.footballMode);
    expect(MichaelCommandParser.parse('توپ رو دنبال کن')?.type,
        MichaelCommandType.footballMode);
  });

  test('stop command retains priority', () {
    expect(MichaelCommandParser.parse('مایکل وایسا')?.type,
        MichaelCommandType.stop);
  });
}
