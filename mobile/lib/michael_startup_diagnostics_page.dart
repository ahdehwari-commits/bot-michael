import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'services/michael_startup_diagnostics.dart';

class MichaelStartupDiagnosticsPage extends StatefulWidget {
  const MichaelStartupDiagnosticsPage({super.key});

  @override
  State<MichaelStartupDiagnosticsPage> createState() =>
      _MichaelStartupDiagnosticsPageState();
}

class _MichaelStartupDiagnosticsPageState
    extends State<MichaelStartupDiagnosticsPage> {
  String _report = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final report = await MichaelStartupDiagnostics.readAll();
    if (!mounted) return;
    setState(() {
      _report = report;
      _loading = false;
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _report));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('گزارش راه‌اندازی کپی شد.')),
    );
  }

  Future<void> _clear() async {
    await MichaelStartupDiagnostics.clear();
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('گزارش قبلی پاک شد.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('گزارش راه‌اندازی و خطاها'),
          actions: [
            IconButton(
              tooltip: 'به‌روزرسانی گزارش',
              onPressed: _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'هر مرحله با کد مستقل، زمان دقیق، ترتیب رخداد و سطح اولویت INFO/WARNING/ERROR/CRITICAL ثبت می‌شود. '
                  'آخرین کد ثبت‌شده پیش از توقف، مسیر بررسی را مشخص می‌کند.',
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _report.isEmpty || _loading ? null : _copy,
                      icon: const Icon(Icons.copy),
                      label: const Text('کپی گزارش'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('بازخوانی'),
                    ),
                    TextButton.icon(
                      onPressed: _report.isEmpty || _loading ? null : _clear,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('پاک‌کردن'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0C1625),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF26364B)),
                    ),
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _report.isEmpty
                            ? const Center(
                                child: Text(
                                  'هنوز گزارشی ثبت نشده است.',
                                  style: TextStyle(color: Colors.white60),
                                ),
                              )
                            : SingleChildScrollView(
                                child: SelectableText(
                                  _report,
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
