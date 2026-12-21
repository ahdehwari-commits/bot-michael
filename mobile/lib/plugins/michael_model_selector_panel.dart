import 'dart:async';

import 'package:flutter/material.dart';

import 'michael_model_hub_registry.dart';

class MichaelModelSelectorPanel extends StatefulWidget {
  const MichaelModelSelectorPanel({
    super.key,
    required this.registry,
    required this.loadSelection,
    required this.onSelectionChanged,
  });

  final MichaelModelHubRegistry registry;
  final Future<String?> Function(String role) loadSelection;
  final Future<void> Function(String role, String providerId) onSelectionChanged;

  @override
  State<MichaelModelSelectorPanel> createState() => _MichaelModelSelectorPanelState();
}

class _MichaelModelSelectorPanelState extends State<MichaelModelSelectorPanel> {
  StreamSubscription<int>? _subscription;
  final Map<String, String?> _selected = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _subscription = widget.registry.changes.listen((_) {
      if (mounted) setState(() {});
    });
    unawaited(_loadSelections());
  }

  Future<void> _loadSelections() async {
    const roles = ['general', 'knowledge', 'training'];
    final values = <String, String?>{};
    for (final role in roles) {
      try {
        values[role] = await widget.loadSelection(role);
      } catch (_) {
        values[role] = null;
      }
    }
    if (!mounted) return;
    setState(() {
      _selected
        ..clear()
        ..addAll(values);
      _loading = false;
    });
  }

  String _stateLabel(MichaelModelProviderState state) => switch (state) {
    MichaelModelProviderState.installed => 'نصب شده؛ در انتظار موتور اجرا',
    MichaelModelProviderState.ready => 'آماده اجرا',
    MichaelModelProviderState.running => 'در حال اجرا',
    MichaelModelProviderState.unavailable => 'در دسترس نیست',
  };

  Widget _selector(String role, String title, IconData icon) {
    final entries = widget.registry.providersForRole(role);
    final selected = _selected[role];
    final selectedIsPresent = entries.any((entry) => entry.id == selected);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: const Color(0xFF62D7C4)),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 6),
          if (_loading)
            const LinearProgressIndicator(minHeight: 2)
          else if (entries.isEmpty)
            const Text(
              'هنوز افزونه‌ای موتوری برای این بخش معرفی نکرده است.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            )
          else
            DropdownButtonFormField<String>(
              value: selectedIsPresent ? selected : null,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              hint: const Text('انتخاب موتور'),
              items: [
                for (final entry in entries)
                  DropdownMenuItem<String>(
                    value: entry.id,
                    enabled: entry.selectable,
                    child: Text(
                      entry.displayName + ' · ' + _stateLabel(entry.state),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (providerId) async {
                if (providerId == null) return;
                try {
                  await widget.onSelectionChanged(role, providerId);
                  if (mounted) setState(() => _selected[role] = providerId);
                } catch (error) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('انتخاب موتور انجام نشد: $error')),
                  );
                }
              },
            ),
          if (selected != null && !selectedIsPresent)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'موتور ذخیره‌شده فعلاً غیرفعال یا حذف شده است؛ با فعال‌سازی دوباره افزونه قابل بازیابی است.',
                style: TextStyle(color: Colors.amber, fontSize: 11),
              ),
            ),
          if (entries.any((entry) => entry.state == MichaelModelProviderState.unavailable))
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'برخی موتورها به دلیل ناسازگاری یا نبود پیش‌نیاز غیرفعال هستند.',
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasTrainingProvider =
        widget.registry.providersForRole('training').isNotEmpty;
    return Card(
      color: const Color(0xFF111C2B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFF26364B)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'موتورهای مایکل',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            _selector('general', 'موتور هوش عمومی', Icons.psychology_outlined),
            _selector('knowledge', 'موتور دانایی و دانش', Icons.menu_book_outlined),
            if (hasTrainingProvider)
              _selector('training', 'موتور آموزشی افزونه', Icons.school_outlined),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
