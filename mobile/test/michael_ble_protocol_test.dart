import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_ble_protocol.dart';
import 'package:michael_mobile/services/robot_command_parser.dart';

void main() {
  group('Michael BLE protocol v1', () {
    test('CRC-8 check value matches the standard 123456789 vector', () {
      expect(
        MichaelBleCrc8.compute('123456789'.codeUnits),
        0xF4,
      );
    });

    test('encodes signed motor speeds as int8 two-complement bytes', () {
      final packet = MichaelBleCommandFrame(
        sequence: 7,
        mode: MichaelBleMode.drive,
        left: -100,
        right: 65,
      ).encode();

      expect(packet, hasLength(8));
      expect(packet[0], 1);
      expect(packet[1], 7);
      expect(packet[2], MichaelBleMode.drive.index);
      expect(packet[3], 156);
      expect(packet[4], 65);
      expect(packet[5], 0);
      expect(packet[6], 0);
      expect(packet[7], MichaelBleCrc8.compute(packet.sublist(0, 7)));
    });

    test('STOP packet always contains zero motor values', () {
      final packet = MichaelBleCommandFrame.stop(sequence: 255).encode();
      expect(packet.sublist(2, 7), <int>[0, 0, 0, 0, 0]);
    });

    test('heartbeat is exactly three bytes with CRC', () {
      final packet = const MichaelBleHeartbeatFrame(sequence: 12).encode();
      expect(packet, hasLength(3));
      expect(packet, <int>[
        1,
        12,
        MichaelBleCrc8.compute(<int>[1, 12]),
      ]);
    });

    test('rejects simultaneous wheel and arm commands', () {
      expect(
        () => MichaelBleCommandFrame(
          sequence: 1,
          mode: MichaelBleMode.drive,
          left: 30,
          arm: 30,
        ).encode(),
        throwsArgumentError,
      );
      expect(
        () => MichaelBleCommandFrame(
          sequence: 2,
          mode: MichaelBleMode.arm,
          right: 20,
          arm: 40,
        ).encode(),
        throwsArgumentError,
      );
    });

    test('rejects invalid speeds and non-zero STOP packets', () {
      expect(
        () => MichaelBleCommandFrame(
          sequence: 1,
          mode: MichaelBleMode.drive,
          left: 101,
        ).encode(),
        throwsRangeError,
      );
      expect(
        () => MichaelBleCommandFrame(
          sequence: 1,
          mode: MichaelBleMode.stop,
          left: 1,
        ).encode(),
        throwsArgumentError,
      );
    });
  group('Michael Persian command parser', () {
    test('recognizes basic movement and STOP', () {
      expect(MichaelCommandParser.parse('مایکل برو جلو')?.type,
          MichaelCommandType.moveForward);
      expect(MichaelCommandParser.parse('برو عقب')?.type,
          MichaelCommandType.moveBackward);
      expect(MichaelCommandParser.parse('به چپ')?.type,
          MichaelCommandType.turnLeft);
      expect(MichaelCommandParser.parse('به راست')?.type,
          MichaelCommandType.turnRight);
      expect(MichaelCommandParser.parse('برو جلو، توقف کن')?.type,
          MichaelCommandType.stop);
    });

    test('recognizes arm and Persian-digit rotation commands', () {
      expect(MichaelCommandParser.parse('بازو را بالا ببر')?.type,
          MichaelCommandType.armUp);
      expect(MichaelCommandParser.parse('بازو پایین')?.type,
          MichaelCommandType.armDown);
      final rotate = MichaelCommandParser.parse('مایکل ۱۸۰ درجه بچرخ');
      expect(rotate?.type, MichaelCommandType.rotate);
      expect(rotate?.degrees, 180);
    });

    test('does not interpret negated movement as a command', () {
      expect(MichaelCommandParser.parse('حرکت نکن'), isNull);
      expect(MichaelCommandParser.parse('نرو جلو'), isNull);
    });
  });

  });
}
