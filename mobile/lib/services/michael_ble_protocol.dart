/// Wire-format codec for Michael's BLE GATT control service.
///
/// This file encodes application payloads only. It does not scan, connect,
/// open Bluetooth Classic/SPP, or drive hardware.
enum MichaelBleMode { stop, drive, arm }

class MichaelBleCommandFrame {
  const MichaelBleCommandFrame({
    required this.sequence,
    required this.mode,
    this.left = 0,
    this.right = 0,
    this.arm = 0,
  });

  final int sequence;
  final MichaelBleMode mode;
  final int left;
  final int right;
  final int arm;

  List<int> encode() {
    _checkByte(sequence, 'sequence');
    _checkSpeed(left, 'left');
    _checkSpeed(right, 'right');
    _checkSpeed(arm, 'arm');

    switch (mode) {
      case MichaelBleMode.stop:
        if (left != 0 || right != 0 || arm != 0) {
          throw ArgumentError('STOP requires all motor speeds to be zero.');
        }
        break;
      case MichaelBleMode.drive:
        if (arm != 0) {
          throw ArgumentError('DRIVE cannot activate the arm motor.');
        }
        break;
      case MichaelBleMode.arm:
        if (left != 0 || right != 0) {
          throw ArgumentError('ARM cannot activate either wheel motor.');
        }
        break;
    }

    final payload = <int>[
      0x01,
      sequence,
      mode.index,
      _toUnsignedInt8(left),
      _toUnsignedInt8(right),
      _toUnsignedInt8(arm),
      0x00, // Reserved flags must remain zero in protocol v1.
    ];
    return <int>[...payload, MichaelBleCrc8.compute(payload)];
  }

  static MichaelBleCommandFrame stop({required int sequence}) =>
      MichaelBleCommandFrame(
        sequence: sequence,
        mode: MichaelBleMode.stop,
      );
}

class MichaelBleHeartbeatFrame {
  const MichaelBleHeartbeatFrame({required this.sequence});

  final int sequence;

  /// Three bytes: protocol version, sequence, CRC-8.
  List<int> encode() {
    _checkByte(sequence, 'sequence');
    final payload = <int>[0x01, sequence];
    return <int>[...payload, MichaelBleCrc8.compute(payload)];
  }
}

class MichaelBleCrc8 {
  const MichaelBleCrc8._();

  /// CRC-8/SMBUS parameters: poly 0x07, init 0x00, refin/refout false, xorout 0.
  static int compute(List<int> bytes) {
    var crc = 0;
    for (final byte in bytes) {
      _checkByte(byte, 'CRC input');
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc & 0x80) != 0 ? ((crc << 1) ^ 0x07) : (crc << 1);
        crc &= 0xFF;
      }
    }
    return crc;
  }
}

int _toUnsignedInt8(int value) => value < 0 ? value + 256 : value;

void _checkSpeed(int value, String name) {
  if (value < -100 || value > 100) {
    throw RangeError('$name speed must be between -100 and 100.');
  }
}

void _checkByte(int value, String name) {
  if (value < 0 || value > 255) {
    throw RangeError('$name must be between 0 and 255.');
  }
}
