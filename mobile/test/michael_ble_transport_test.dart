import 'package:flutter_test/flutter_test.dart';
import '../lib/services/michael_ble_protocol.dart';
import '../lib/services/michael_ble_transport.dart';

void main() {
  group('Michael BLE telemetry', () {
    test('decodes a valid v1 telemetry packet', () {
      final payload = <int>[
        1, // version
        0x07, // connected, heartbeat fresh, hardware mapping verified
        0, // STOP
        1, // reason
        0xF4, 0x01, // 500mV, little-endian
        9, // command sequence
      ];
      final packet = <int>[
        ...payload,
        MichaelBleCrc8.compute(payload),
      ];

      final telemetry = MichaelBleTelemetry.tryDecode(packet);

      expect(telemetry, isNotNull);
      expect(telemetry!.linkConnected, isTrue);
      expect(telemetry.heartbeatFresh, isTrue);
      expect(telemetry.hardwareMappingVerified, isTrue);
      expect(telemetry.emergencyStopLatched, isFalse);
      expect(telemetry.mode, MichaelBleMode.stop);
      expect(telemetry.reason, 1);
      expect(telemetry.batteryMillivolts, 500);
      expect(telemetry.sequence, 9);
    });

    test('represents unconfigured battery measurement as null', () {
      final payload = <int>[1, 0x01, 0, 0, 0xFF, 0xFF, 0];
      final packet = <int>[
        ...payload,
        MichaelBleCrc8.compute(payload),
      ];

      expect(
        MichaelBleTelemetry.tryDecode(packet)?.batteryMillivolts,
        isNull,
      );
    });

    test('rejects invalid length and CRC', () {
      expect(MichaelBleTelemetry.tryDecode([1, 2, 3]), isNull);

      final packet = <int>[1, 1, 0, 0, 0xFF, 0xFF, 0, 0];
      expect(MichaelBleTelemetry.tryDecode(packet), isNull);
    });
  });
}
