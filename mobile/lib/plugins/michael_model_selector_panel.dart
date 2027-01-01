import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';

import 'michael_model_hub_registry.dart';

class MichaelModelSelectorPanel extends StatefulWidget {
  const MichaelModelSelectorPanel({
    super.key,
    required this.registry,
    required this.loadSelection,
    required this.onSelectionChanged,
    required this.onImportQwenModel,
  });

  final MichaelModelHubRegistry registry;
  final Future<String?> Function(String role) loadSelection;
  final Future<void> Function(String role, String providerId) onSelectionChanged;
  final Future<void> Function(File source) onImportQwenModel;

  @override
  State<MichaelModelSelectorPanel> createState() => _MichaelModelSelectorPanelState();
}

class _MichaelModelSelectorPanelState extends State<MichaelModelSelectorPanel> {
  StreamSubscription<int>? _subscription;
  final Map<String, String?> _selected = {};
  bool _loading = true;
  bool _importingQwen = false;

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

  Future<void> _pickQwenModel() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['gguf'],
        allowMultiple: false,
        withData: false,
      );
      if (result == null || result.files.isEmpty) return;
      final path = result.files.single.path;
      if (path == null || path.isEmpty) {
        throw StateError('مسیر فایل GGUF از انتخاب‌گر دریافت نشد.');
      }
      if (mounted) setState(() => _importingQwen = true);
      await widget.onImportQwenModel(File(path));
      final selected = await widget.loadSelection('general');
      if (!mounted) return;
      setState(() {
        _selected['general'] = selected;
        _importingQwen = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('فایل Qwen بررسی و به حافظه داخلی مایکل اضافه شد.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _importingQwen = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('نصب مدل Qwen ناموفق بود: $error')),
      );
    }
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
          else
            DropdownButtonFormField<String>(
              value: selectedIsPresent ? selected : null,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              hint: Text(entries.isEmpty ? 'موتوری نصب نشده است' : 'انتخاب موتور'),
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
            if (widget.registry.providers.any((entry) => entry.id == 'com.michael.qwen.local')) ...[
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: _importingQwen ? null : _pickQwenModel,
                icon: _importingQwen
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.folder_open_outlined),
                label: Text(_importingQwen ? 'در حال بررسی و نصب مدل...' : 'وارد کردن فایل Qwen GGUF'),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  'فایل Qwen2.5-0.5B-Instruct با قالب GGUF و شناسه Q4_K_M را انتخاب کن؛ فایل فقط پس از بررسی سرآیند به فضای خصوصی برنامه کپی می‌شود.',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
            ],
            _selector('knowledge', 'موتور دانایی و دانش', Icons.menu_book_outlined),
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
