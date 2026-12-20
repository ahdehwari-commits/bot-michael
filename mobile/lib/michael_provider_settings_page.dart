import 'package:flutter/material.dart';

import 'plugins/michael_provider_preferences.dart';

class MichaelProviderSettingsPage extends StatefulWidget {
  const MichaelProviderSettingsPage({super.key, required this.preferences});

  final MichaelProviderPreferences preferences;

  @override
  State<MichaelProviderSettingsPage> createState() =>
      _MichaelProviderSettingsPageState();
}

class _MichaelProviderSettingsPageState
    extends State<MichaelProviderSettingsPage> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await widget.preferences.initialize();
    if (mounted) setState(() => _loading = false);
  }

  String _capabilityTitle(MichaelProviderCapability capability) {
    switch (capability) {
      case MichaelProviderCapability.chat:
        return 'موتورهای هوش و گفتگو';
      case MichaelProviderCapability.speechToText:
        return 'موتورهای تشخیص گفتار';
      case MichaelProviderCapability.textToSpeech:
        return 'موتورهای تبدیل متن به صدا';
    }
  }

  Future<void> _edit(MichaelProviderProfile profile) async {
    final priority = TextEditingController(text: profile.priority.toString());
    final timeout = TextEditingController(
      text: (profile.responseTimeoutMs / 1000).toStringAsFixed(
        profile.responseTimeoutMs % 1000 == 0 ? 0 : 1,
      ),
    );
    final availability = TextEditingController(
      text: profile.availabilityTimeoutMs == null
          ? ''
          : (profile.availabilityTimeoutMs! / 1000).toString(),
    );
    final listen = TextEditingController(
      text: profile.listenDurationMs == null
          ? ''
          : (profile.listenDurationMs! / 1000).toString(),
    );
    final pause = TextEditingController(
      text: profile.pauseDurationMs == null
          ? ''
          : (profile.pauseDurationMs! / 1000).toString(),
    );
    final startup = TextEditingController(
      text: profile.startupTimeoutMs == null ? '' : (profile.startupTimeoutMs! / 1000).toString(),
    );
    var enabled = profile.enabled;

    final updated = await showDialog<MichaelProviderProfile>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(profile.displayName),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('فعال'),
                  value: enabled,
                  onChanged: (value) => setDialogState(() => enabled = value),
                ),
                _numberField(priority, 'اولویت (شماره)'),
                _numberField(timeout, 'مهلت پاسخ (ثانیه)'),
                if (profile.availabilityTimeoutMs != null)
                  _numberField(availability, 'مهلت بررسی آماده‌بودن (ثانیه)'),
                if (profile.listenDurationMs != null)
                  _numberField(listen, 'مدت شنیدن (ثانیه)'),
                if (profile.pauseDurationMs != null)
                  _numberField(pause, 'مکث تشخیص گفتار (ثانیه)'),
                if (profile.startupTimeoutMs != null)
                  _numberField(startup, 'مهلت شروع موتور (ثانیه)'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () {
                final p = int.tryParse(priority.text.trim());
                final t = double.tryParse(timeout.text.trim());
                final a = availability.text.trim().isEmpty
                    ? null
                    : double.tryParse(availability.text.trim());
                final l = listen.text.trim().isEmpty
                    ? null
                    : double.tryParse(listen.text.trim());
                final pauseValue = pause.text.trim().isEmpty
                    ? null
                    : double.tryParse(pause.text.trim());
                final startupValue = startup.text.trim().isEmpty
                    ? null : double.tryParse(startup.text.trim());
                if (p == null || p < 1 || t == null || t <= 0 ||
                    (availability.text.trim().isNotEmpty && (a == null || a <= 0)) ||
                    (listen.text.trim().isNotEmpty && (l == null || l <= 0)) ||
                    (pause.text.trim().isNotEmpty && (pauseValue == null || pauseValue <= 0)) ||
                    (startup.text.trim().isNotEmpty && (startupValue == null || startupValue <= 0))) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('مقادیر عددی معتبر وارد کن.')),
                  );
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  profile.copyWith(
                    priority: p,
                    startupTimeoutMs: startupValue == null ? null : (startupValue * 1000).round(),
                    enabled: enabled,
                    responseTimeoutMs: (t * 1000).round(),
                    availabilityTimeoutMs:
                        a == null ? null : (a * 1000).round(),
                    listenDurationMs: l == null ? null : (l * 1000).round(),
                    pauseDurationMs:
                        pauseValue == null ? null : (pauseValue * 1000).round(),
                  ),
                );
              },
              child: const Text('ذخیره'),
            ),
          ],
        ),
      ),
    );

    if (updated != null) {
      await widget.preferences.update(updated);
      if (mounted) setState(() {});
    }
  }

  Widget _numberField(TextEditingController controller, String label) =>
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label),
        ),
      );

  Future<void> _move(MichaelProviderProfile profile, int offset) async {
    await widget.preferences.moveProvider(profile.id, offset);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('اولویت و زمان موتورهای مایکل')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'ترتیب و مهلت هر موتور مستقل است. مقادیر اولیه از رفتار نسخهٔ قبلی مایکل برداشته شده‌اند؛ تغییرات شما پس از به‌روزرسانی افزونه حفظ می‌شوند.',
            style: TextStyle(color: Colors.white70, height: 1.5),
          ),
          const SizedBox(height: 16),
          for (final capability in MichaelProviderCapability.values) ...[
            Text(
              _capabilityTitle(capability),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final profile in widget.preferences.forCapability(capability))
              Card(
                child: ListTile(
                  leading: CircleAvatar(child: Text('${profile.priority}')),
                  title: Text(profile.displayName),
                  subtitle: Text(
                    'مهلت پاسخ: ${(profile.responseTimeoutMs / 1000).toStringAsFixed(1)} ثانیه'
                    '${profile.listenDurationMs == null ? '' : ' • شنیدن: ${profile.listenDurationMs! ~/ 1000} ثانیه'}'
                    '${profile.pauseDurationMs == null ? '' : ' • مکث: ${profile.pauseDurationMs! ~/ 1000} ثانیه'}'
                    '\n${profile.enabled ? 'فعال' : 'غیرفعال'} • شناسه: ${profile.id}',
                  ),
                  isThreeLine: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'انتقال به بالا',
                        icon: const Icon(Icons.arrow_upward),
                        onPressed: profile.id == widget.preferences.forCapability(capability).first.id
                            ? null : () => _move(profile, -1),
                      ),
                      IconButton(
                        tooltip: 'انتقال به پایین',
                        icon: const Icon(Icons.arrow_downward),
                        onPressed: profile.id == widget.preferences.forCapability(capability).last.id
                            ? null : () => _move(profile, 1),
                      ),
                    ],
                  ),
                  onTap: () => _edit(profile),
                ),
              ),
            const SizedBox(height: 18),
          ],
        ],
      ),
    );
  }
}
