import 'dart:async';
import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import 'michael_ble_protocol.dart';

const String michaelBleDeviceName = 'Michael-Robot';
const String michaelBleServiceUuid =
    '7A1E0001-6D7A-4C5B-9D31-6A4D49434841';
const String michaelBleCommandUuid =
    '7A1E0002-6D7A-4C5B-9D31-6A4D49434841';
const String michaelBleHeartbeatUuid =
    '7A1E0003-6D7A-4C5B-9D31-6A4D49434841';
const String michaelBleTelemetryUuid =
    '7A1E0004-6D7A-4C5B-9D31-6A4D49434841';
const String michaelBleSafetyUuid =
    '7A1E0005-6D7A-4C5B-9D31-6A4D49434841';

enum MichaelBleStatus {
  disconnected,
  scanning,
  connecting,
  connected,
  error,
}

class MichaelBleTelemetry {
  const MichaelBleTelemetry({
    required this.flags,
    required this.mode,
    required this.reason,
    required this.batteryMillivolts,
    required this.sequence,
  });

  final int flags;
  final MichaelBleMode mode;
  final int reason;
  final int? batteryMillivolts;
  final int sequence;

  bool get linkConnected => (flags & 0x01) != 0;
  bool get heartbeatFresh => (flags & 0x02) != 0;
  bool get hardwareMappingVerified => (flags & 0x04) != 0;
  bool get emergencyStopLatched => (flags & 0x08) != 0;
  bool get motorOutputsEnabled => (flags & 0x10) != 0;

  static MichaelBleTelemetry? tryDecode(List<int> bytes) {
    if (bytes.length != 8 || bytes[0] != 1) return null;
    if (MichaelBleCrc8.compute(bytes.sublist(0, 7)) != bytes[7]) {
      return null;
    }
    if (bytes[2] > 2) return null;

    final battery = bytes[4] | (bytes[5] << 8);
    return MichaelBleTelemetry(
      flags: bytes[1],
      mode: MichaelBleMode.values[bytes[2]],
      reason: bytes[3],
      batteryMillivolts: battery == 0xFFFF ? null : battery,
      sequence: bytes[6],
    );
  }
}

/// BLE-only central transport for the Michael robot.\n/// The peripheral advertises as Michael-Robot and must expose the custom\n/// Michael GATT service; Bluetooth Classic/SPP modules such as HC-05 are\n/// intentionally not supported by this transport.
///
/// Motion is gated by live firmware telemetry. The old compile-time lock is
/// removed; firmware must still confirm mapping, fresh heartbeat and released E-stop.
class MichaelBleTransport {
  MichaelBleTransport();

  final StreamController<MichaelBleStatus> _statusController =
      StreamController<MichaelBleStatus>.broadcast();
  final StreamController<MichaelBleTelemetry> _telemetryController =
      StreamController<MichaelBleTelemetry>.broadcast();

  BluetoothDevice? _device;
  BluetoothCharacteristic? _commandCharacteristic;
  BluetoothCharacteristic? _heartbeatCharacteristic;
  BluetoothCharacteristic? _telemetryCharacteristic;
  BluetoothCharacteristic? _safetyCharacteristic;
  StreamSubscription<List<ScanResult>>? _scanSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  StreamSubscription<List<int>>? _telemetrySubscription;
  Timer? _heartbeatTimer;

  MichaelBleStatus _status = MichaelBleStatus.disconnected;
  int _commandSequence = 0;
  int _heartbeatSequence = 0;
  bool _heartbeatWriteInProgress = false;
  bool _handlingLinkLoss = false;
  bool _disposed = false;
  MichaelBleTelemetry? _latestTelemetry;
  MichaelBleMode _lastRequestedMotionMode = MichaelBleMode.stop;

  Stream<MichaelBleStatus> get statusStream => _statusController.stream;
  Stream<MichaelBleTelemetry> get telemetryStream =>
      _telemetryController.stream;
  MichaelBleStatus get status => _status;
  MichaelBleTelemetry? get latestTelemetry => _latestTelemetry;
  bool get isConnected => _status == MichaelBleStatus.connected;

  void _setStatus(MichaelBleStatus value) {
    _status = value;
    if (!_disposed) _statusController.add(value);
  }

  Future<void> _requestAndroidBlePermissions() async {
    if (!Platform.isAndroid) return;
    final statuses = await <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ].request();
    if (statuses.values.any((status) => !status.isGranted)) {
      throw StateError(
        'مجوزهای اسکن و اتصال BLE داده نشده‌اند؛ از تنظیمات برنامه، دسترسی Nearby devices را فعال کن.',
      );
    }
  }

  Future<void> scanAndConnect({
    Duration scanTimeout = const Duration(seconds: 10),
  }) async {
    if (_disposed) throw StateError('BLE transport has been disposed.');
    if (isConnected) return;

    _setStatus(MichaelBleStatus.scanning);
    try {
      await _requestAndroidBlePermissions();
      final supported = await FlutterBluePlus.isSupported;
      if (!supported) {
        throw StateError('این دستگاه از BLE پشتیبانی نمی‌کند.');
      }

      await FlutterBluePlus.adapterState
          .firstWhere((state) => state == BluetoothAdapterState.on)
          .timeout(
            const Duration(seconds: 8),
            onTimeout: () => throw StateError('بلوتوث گوشی خاموش یا مجوز آن غیرفعال است.'),
          );

      final found = Completer<BluetoothDevice>();
      await _scanSubscription?.cancel();
      _scanSubscription = FlutterBluePlus.onScanResults.listen((results) {
        for (final result in results) {
          final advertisedName = result.advertisementData.advName;
          final hasService = result.advertisementData.serviceUuids
              .contains(Guid(michaelBleServiceUuid));
          if (hasService && (advertisedName.isEmpty || advertisedName == michaelBleDeviceName)) {
            if (!found.isCompleted) found.complete(result.device);
            break;
          }
        }
      });

      await FlutterBluePlus.startScan(
        withServices: [Guid(michaelBleServiceUuid)],
        timeout: scanTimeout,
      );
      final device = await found.future.timeout(scanTimeout);
      await FlutterBluePlus.stopScan();
      _setStatus(MichaelBleStatus.connecting);

      await device.connect(timeout: const Duration(seconds: 12), license: License.nonprofit);
      _device = device;

      final services = await device.discoverServices();
      final service = services.firstWhere(
        (item) => item.uuid == Guid(michaelBleServiceUuid),
        orElse: () => throw StateError('سرویس BLE مایکل پیدا نشد.'),
      );

      BluetoothCharacteristic characteristic(String uuid) =>
          service.characteristics.firstWhere(
            (item) => item.uuid == Guid(uuid),
            orElse: () => throw StateError('مشخصه BLE پیدا نشد: $uuid'),
          );

      _commandCharacteristic = characteristic(michaelBleCommandUuid);
      _heartbeatCharacteristic = characteristic(michaelBleHeartbeatUuid);
      _telemetryCharacteristic = characteristic(michaelBleTelemetryUuid);
      _safetyCharacteristic = characteristic(michaelBleSafetyUuid);

      _connectionSubscription = device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          unawaited(_handleLinkLost());
        }
      });
      device.cancelWhenDisconnected(
        _connectionSubscription!,
        delayed: true,
        next: true,
      );

      await _telemetryCharacteristic!.setNotifyValue(true);
      _telemetrySubscription =
          _telemetryCharacteristic!.onValueReceived.listen((bytes) {
        final telemetry = MichaelBleTelemetry.tryDecode(bytes);
        if (telemetry != null && !_disposed) {
          _latestTelemetry = telemetry;
          _telemetryController.add(telemetry);
        }
      });
      device.cancelWhenDisconnected(_telemetrySubscription!);

      _setStatus(MichaelBleStatus.connected);
      _startHeartbeat();
      await sendStop();
    } catch (_) {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {
        // Scanning may not have started.
      }
      _heartbeatTimer?.cancel();
      final device = _device;
      _device = null;
      if (device != null) {
        try {
          await device.disconnect();
        } catch (_) {
          // Keep the original connection error.
        }
      }
      _commandCharacteristic = null;
      _heartbeatCharacteristic = null;
      _telemetryCharacteristic = null;
      _safetyCharacteristic = null;
      _setStatus(MichaelBleStatus.error);
      rethrow;
    } finally {
      await _scanSubscription?.cancel();
      _scanSubscription = null;
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _sendHeartbeat(),
    );
    unawaited(_sendHeartbeat());
  }

  Future<void> _sendHeartbeat() async {
    final characteristic = _heartbeatCharacteristic;
    if (!isConnected ||
        characteristic == null ||
        _heartbeatWriteInProgress) {
      return;
    }
    _heartbeatWriteInProgress = true;
    try {
      final frame =
          MichaelBleHeartbeatFrame(sequence: _heartbeatSequence).encode();
      _heartbeatSequence = (_heartbeatSequence + 1) & 0xFF;
      await characteristic.write(frame, withoutResponse: true);
    } catch (_) {
      await _handleLinkLost();
    } finally {
      _heartbeatWriteInProgress = false;
    }
  }

  Future<void> sendStop() async {
    final characteristic = _commandCharacteristic;
    if (!isConnected || characteristic == null) return;
    final frame =
        MichaelBleCommandFrame.stop(sequence: _nextCommandSequence()).encode();
    await characteristic.write(frame, withoutResponse: false);
    _lastRequestedMotionMode = MichaelBleMode.stop;
  }

  void _ensureMotionPermitted({required MichaelBleMode requestedMode}) {
    if (!isConnected) throw StateError('کنترلر مایکل از طریق BLE متصل نیست.');
    final telemetry = _latestTelemetry;
    if (telemetry == null || !telemetry.linkConnected || !telemetry.heartbeatFresh) {
      throw StateError('تله‌متری معتبر یا ضربان زنده Firmware دریافت نشده است.');
    }
    if (!telemetry.hardwareMappingVerified) {
      throw StateError('Firmware هنوز نگاشت سخت‌افزار را تأیید نکرده است.');
    }
    if (telemetry.emergencyStopLatched) {
      throw StateError('توقف اضطراری فعال است؛ ابتدا علت را بررسی و توقف را آزاد کن.');
    }
    if ((telemetry.mode != MichaelBleMode.stop &&
            telemetry.mode != requestedMode) ||
        (_lastRequestedMotionMode != MichaelBleMode.stop &&
            _lastRequestedMotionMode != requestedMode)) {
      throw StateError('برای جابه‌جایی بین حرکت چرخ‌ها و بازوی ربات، ابتدا فرمان توقف مستقل صادر کن.');
    }
  }

  Future<void> sendDrive({required int left, required int right}) async {
    _ensureMotionPermitted(requestedMode: MichaelBleMode.drive);
    await _sendMotion(MichaelBleCommandFrame(
      sequence: _nextCommandSequence(),
      mode: MichaelBleMode.drive,
      left: left,
      right: right,
    ));
    _lastRequestedMotionMode = MichaelBleMode.drive;
  }

  Future<void> sendArm({required int speed}) async {
    _ensureMotionPermitted(requestedMode: MichaelBleMode.arm);
    await _sendMotion(MichaelBleCommandFrame(
      sequence: _nextCommandSequence(),
      mode: MichaelBleMode.arm,
      arm: speed,
    ));
    _lastRequestedMotionMode = MichaelBleMode.arm;
  }

  Future<void> _sendMotion(MichaelBleCommandFrame command) async {
    if (!isConnected || _commandCharacteristic == null) {
      throw StateError('کنترلر مایکل از طریق BLE متصل نیست.');
    }
    await _commandCharacteristic!.write(command.encode(),
        withoutResponse: false);
  }

  Future<void> setEmergencyStop(bool latched) async {
    final characteristic = _safetyCharacteristic;
    if (!isConnected || characteristic == null) {
      throw StateError('کنترلر مایکل از طریق BLE متصل نیست.');
    }
    if (!latched) await sendStop();
    final payload = <int>[1, latched ? 1 : 2];
    final frame = <int>[
      ...payload,
      MichaelBleCrc8.compute(payload),
    ];
    await characteristic.write(frame, withoutResponse: false);
  }

  int _nextCommandSequence() {
    final current = _commandSequence;
    _commandSequence = (_commandSequence + 1) & 0xFF;
    return current;
  }

  Future<void> _handleLinkLost() async {
    if (_handlingLinkLoss) return;
    _handlingLinkLoss = true;
    final device = _device;
    _device = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    await _telemetrySubscription?.cancel();
    _telemetrySubscription = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    _latestTelemetry = null;
    _lastRequestedMotionMode = MichaelBleMode.stop;
    _commandCharacteristic = null;
    _heartbeatCharacteristic = null;
    _telemetryCharacteristic = null;
    _safetyCharacteristic = null;
    if (device != null) {
      try {
        await device.disconnect();
      } catch (_) {
        // The peripheral may already have disconnected.
      }
    }
    if (!_disposed) _setStatus(MichaelBleStatus.disconnected);
    _handlingLinkLoss = false;
    // No phone-side STOP can be guaranteed after link loss. ESP32 watchdog
    // must stop all motors locally when the 500ms heartbeat expires.
  }

  Future<void> disconnect() async {
    if (isConnected) {
      try {
        await sendStop();
      } catch (_) {
        // Firmware watchdog remains the final safety mechanism.
      }
    }
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final device = _device;
    _device = null;
    if (device != null) {
      try {
        await device.disconnect();
      } catch (_) {
        // The link may already have been dropped by the peripheral.
      }
    }
    await _handleLinkLost();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    await disconnect();
    _disposed = true;
    await _scanSubscription?.cancel();
    await _connectionSubscription?.cancel();
    await _telemetrySubscription?.cancel();
    await _statusController.close();
    await _telemetryController.close();
  }
}
