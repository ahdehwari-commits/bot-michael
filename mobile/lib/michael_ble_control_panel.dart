import 'dart:async';

import 'package:flutter/material.dart';

import 'services/michael_ble_protocol.dart';
import 'services/michael_ble_transport.dart';

class MichaelBleControlPanel extends StatefulWidget {
  const MichaelBleControlPanel({super.key, required this.transport});

  final MichaelBleTransport transport;

  @override
  State<MichaelBleControlPanel> createState() => _MichaelBleControlPanelState();
}

class _MichaelBleControlPanelState extends State<MichaelBleControlPanel> {
  StreamSubscription<MichaelBleStatus>? _statusSubscription;
  StreamSubscription<MichaelBleTelemetry>? _telemetrySubscription;

  MichaelBleStatus _status = MichaelBleStatus.disconnected;
  MichaelBleTelemetry? _telemetry;
  bool _busy = false;
  String _message = 'برای اتصال، برد ESP32 باید Firmware BLE مایکل را اجرا کند.';

  @override
  void initState() {
    super.initState();
    _statusSubscription = widget.transport.statusStream.listen((status) {
      if (!mounted) return;
      setState(() => _status = status);
    });
    _telemetrySubscription = widget.transport.telemetryStream.listen((telemetry) {
      if (!mounted) return;
      setState(() => _telemetry = telemetry);
    });
  }

  Future<void> _connect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = 'در حال جست‌وجوی دستگاه BLE با نام Michael-Robot...';
    });
    try {
      await widget.transport.scanAndConnect();
      if (!mounted) return;
      setState(() => _message =
          'ارتباط BLE برقرار شد؛ قفل ثابت نرم‌افزار برداشته شده است. فرمان حرکت فقط با تأیید زنده Firmware، نگاشت سخت‌افزار، heartbeat و آزادبودن توقف اضطراری ارسال می‌شود.');
    } catch (error) {
      if (!mounted) return;
      setState(() => _message = 'اتصال BLE برقرار نشد: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.transport.disconnect();
      if (mounted) {
        setState(() => _message =
            'ارتباط قطع شد؛ Firmware باید پس از قطع لینک، موتورها را مستقل متوقف کند.');
      }
    } catch (error) {
      if (mounted) setState(() => _message = 'خطا هنگام قطع اتصال: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    try {
      await widget.transport.sendStop();
      if (mounted) setState(() => _message = 'فرمان STOP از طریق BLE ارسال شد.');
    } catch (error) {
      if (mounted) setState(() => _message = 'ارسال STOP ناموفق بود: $error');
    }
  }

  Future<void> _latchEmergencyStop() async {
    try {
      await widget.transport.setEmergencyStop(true);
      if (mounted) setState(() => _message = 'توقف اضطراری نرم‌افزاری قفل شد.');
    } catch (error) {
      if (mounted) setState(() => _message = 'ثبت توقف اضطراری ناموفق بود: $error');
    }
  }

  Future<void> _clearEmergencyStop() async {
    try {
      await widget.transport.setEmergencyStop(false);
      if (mounted) setState(() => _message = 'درخواست آزادسازی توقف ارسال شد؛ وضعیت واقعی را از Telemetry بررسی کن.');
    } catch (error) {
      if (mounted) setState(() => _message = 'آزادسازی توقف ناموفق بود: $error');
    }
  }

  Color get _statusColor {
    switch (_status) {
      case MichaelBleStatus.disconnected:
        return Colors.white70;
      case MichaelBleStatus.scanning:
      case MichaelBleStatus.connecting:
        return const Color(0xFFFFC078);
      case MichaelBleStatus.connected:
        return const Color(0xFF62D7C4);
      case MichaelBleStatus.error:
        return const Color(0xFFFF8585);
    }
  }

  String get _statusLabel {
    switch (_status) {
      case MichaelBleStatus.disconnected:
        return 'قطع';
      case MichaelBleStatus.scanning:
        return 'در حال جست‌وجو';
      case MichaelBleStatus.connecting:
        return 'در حال اتصال';
      case MichaelBleStatus.connected:
        return 'متصل با BLE';
      case MichaelBleStatus.error:
        return 'خطا';
    }
  }

  @override
  void dispose() {
    _statusSubscription?.cancel();
    _telemetrySubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connected = _status == MichaelBleStatus.connected;
    final telemetry = _telemetry;

    final statusColor = _statusColor;

    return Card(
      color: const Color(0xFF111C2B),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: Color(0xFF26364B)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFF8EA8FF).withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.bluetooth_rounded, color: Color(0xFF8EA8FF)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'ارتباط BLE ربات مایکل',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: statusColor.withOpacity(0.35)),
                  ),
                  child: Text(
                    _statusLabel,
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF0C1625),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Text(
                _message,
                style: const TextStyle(color: Colors.white70, height: 1.45),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy
                    ? null
                    : connected
                        ? _disconnect
                        : _connect,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(connected ? Icons.bluetooth_disabled : Icons.bluetooth_searching),
                label: Text(connected ? 'قطع ارتباط BLE' : 'جست‌وجو و اتصال به مایکل'),
              ),
            ),
            if (connected) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _stop,
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text('توقف'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _latchEmergencyStop,
                      icon: const Icon(Icons.emergency),
                      label: const Text('توقف اضطراری'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _clearEmergencyStop,
                icon: const Icon(Icons.lock_open),
                label: const Text('درخواست آزادسازی توقف اضطراری'),
              ),
              const SizedBox(height: 8),
              const Text(
                'قفل ایمنی پویا: فرمان حرکت با تله‌متری معتبر Firmware و تأیید نگاشت فعال می‌شود؛ در غیر این صورت فقط STOP مجاز است.',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
              ),
            ],
            if (telemetry != null) ...[
              const Divider(height: 24),
              Text('وضعیت Firmware: ${telemetry.hardwareMappingVerified ? 'نگاشت تأیید شده' : 'نگاشت تأیید نشده'}'),
              Text('Heartbeat: ${telemetry.heartbeatFresh ? 'تازه' : 'منقضی/دریافت نشده'}'),
              Text('توقف اضطراری: ${telemetry.emergencyStopLatched ? 'قفل' : 'آزاد'}'),
              Text('خروجی موتورها: ${telemetry.motorOutputsEnabled ? 'فعال' : 'غیرفعال'}'),
              Text('ولتاژ باتری: ${telemetry.batteryMillivolts == null ? 'هنوز کالیبره نشده' : '${telemetry.batteryMillivolts} mV'}'),
            ],
          ],
        ),
      ),
    );
  }
}
