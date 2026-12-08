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
          'اتصال BLE برقرار شد. کنترل حرکت تا تأیید سیم‌کشی سخت‌افزار قفل است.');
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

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bluetooth, color: Colors.lightBlueAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'ارتباط BLE ربات مایکل',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Text(
                  _statusLabel,
                  style: TextStyle(
                    color: connected ? Colors.lightGreenAccent : Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(_message, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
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
                'قفل ایمنی فعال: فرمان حرکت تا تأیید برد، درایورها و سیم‌کشی ارسال نمی‌شود.',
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
