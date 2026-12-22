import 'dart:async';

import 'package:flutter/material.dart';

import 'plugins/michael_plugin_manifest.dart';
import 'plugins/michael_plugin_platform.dart';

class MichaelPluginSettingsPage extends StatefulWidget {
  const MichaelPluginSettingsPage({
    super.key,
    required this.platform,
    this.onSettingsChanged,
  });

  final MichaelPluginPlatform platform;
  final Future<void> Function(Map<String, Object?> settings)? onSettingsChanged;

  @override
  State<MichaelPluginSettingsPage> createState() =>
      _MichaelPluginSettingsPageState();
}

class _MichaelPluginSettingsPageState extends State<MichaelPluginSettingsPage> {
  Map<String, Object?> _values = <String, Object?>{};
  bool _loading = true;
  final Set<String> _saving = <String>{};
  final Map<String, String> _drafts = <String, String>{};
  final Map<String, Timer> _autoSaveTimers = <String, Timer>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final values = await widget.platform.loadPluginSettings();
      if (!mounted) return;
      setState(() {
        _values = values;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'بارگذاری تنظیمات افزونه‌ها ناموفق بود: $error';
      });
    }
  }

  Future<void> _save(
    String pluginId,
    MichaelPluginSettingContribution field,
    Object value,
  ) async {
    final key = '$pluginId::${field.id}';
    final storageKey = '$pluginId::${field.id}';
    final previous = _values[storageKey];
    setState(() {
      _saving.add(key);
      _values[storageKey] = value;
    });
    try {
      final message = await widget.platform.updatePluginSetting(
        pluginId: pluginId,
        settingId: field.id,
        value: value,
      );
      final effectiveValues = await widget.platform.loadPluginSettings();
      if (!mounted) return;
      setState(() => _values = effectiveValues);
      // Apply host-owned capabilities immediately after a setting is committed.
      // The settings page does not wait for Navigator.pop to reach the voice pipeline.
      try {
        await widget.onSettingsChanged?.call(effectiveValues);
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('تنظیم ذخیره شد، اما اعمال زنده ناموفق بود: $error')),
          );
        }
      }
      if (message.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (previous == null) {
          _values.remove(storageKey);
        } else {
          _values[storageKey] = previous;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ذخیره تنظیم ${field.label} ناموفق بود: $error')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving.remove(key);
          _drafts.remove(key);
        });
      }
    }
  }

  void _scheduleNumberAutoSave(
    String pluginId,
    MichaelPluginSettingContribution field,
    String raw,
  ) {
    final key = '$pluginId::${field.id}';
    _drafts[key] = raw;
    _autoSaveTimers.remove(key)?.cancel();
    final parsed = num.tryParse(raw.trim());
    if (parsed == null || !parsed.isFinite) return;
    _autoSaveTimers[key] = Timer(const Duration(milliseconds: 600), () {
      if (!mounted || _saving.contains(key) || _drafts[key] != raw) return;
      _autoSaveTimers.remove(key);
      _save(pluginId, field, parsed);
    });
  }

  @override
  void dispose() {
    for (final timer in _autoSaveTimers.values) {
      timer.cancel();
    }
    _autoSaveTimers.clear();
    super.dispose();
  }

  Widget _field(String pluginId, MichaelPluginSettingContribution field) {
    final value = _values['$pluginId::${field.id}'] ?? field.defaultValue;
    final key = '$pluginId::${field.id}';
    final saving = _saving.contains(key);
    final description = field.description == null
        ? null
        : Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, top: 2),
            child: Text(
              field.description!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.white60,
                  ),
            ),
          );

    switch (field.kind) {
      case 'toggle':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: value == true,
              onChanged: saving ? null : (next) => _save(pluginId, field, next),
              title: Text(field.label),
              secondary: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.tune),
            ),
            if (description != null) description,
          ],
        );
      case 'select':
        final selected = field.options.contains(value)
            ? value as String
            : field.options.first;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(field.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (description != null) description,
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: selected,
                isExpanded: true,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: field.options
                    .map((option) => DropdownMenuItem(
                          value: option,
                          child: Text(option),
                        ))
                    .toList(growable: false),
                onChanged: saving
                    ? null
                    : (next) {
                        if (next != null) _save(pluginId, field, next);
                      },
              ),
            ],
          ),
        );
      case 'text':
      case 'number':
        final initial = value?.toString() ?? '';
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(field.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (description != null) description,
              if (field.kind == 'number')
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'با توقف تغییر عدد، تنظیم خودکار ذخیره و اعمال می‌شود؛ دکمه لازم نیست.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 8),
              TextFormField(
                key: ValueKey('$key:$initial'),
                initialValue: initial,
                enabled: !saving,
                maxLength: field.kind == 'text' ? 500 : null,
                keyboardType: field.kind == 'number'
                    ? const TextInputType.numberWithOptions(decimal: true, signed: true)
                    : TextInputType.text,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: field.kind == 'number'
                      ? 'عدد را وارد کن'
                      : 'مقدار را وارد کن',
                  suffixIcon: IconButton(
                    tooltip: 'ذخیره تنظیم',
                    onPressed: saving
                        ? null
                        : () {
                            final raw = _drafts[key] ?? initial;
                            final next = field.kind == 'number'
                                ? num.tryParse(raw.trim())
                                : raw;
                            if (next == null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('عدد معتبر وارد کن.')),
                              );
                            } else {
                              _save(pluginId, field, next);
                            }
                          },
                    icon: saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                  ),
                ),
                onChanged: (raw) {
                  if (field.kind == 'number') {
                    _scheduleNumberAutoSave(pluginId, field, raw);
                  } else {
                    _drafts[key] = raw;
                  }
                },
                onFieldSubmitted: (raw) {
                  _autoSaveTimers.remove(key)?.cancel();
                  final next = field.kind == 'number'
                      ? num.tryParse(raw.trim())
                      : raw;
                  if (next != null) _save(pluginId, field, next);
                },
              ),
            ],
          ),
        );
      default:
        return ListTile(
          title: Text(field.label),
          subtitle: const Text('این نوع تنظیم در این نسخه پشتیبانی نمی‌شود.'),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final plugins = widget.platform.plugins
        .where((plugin) =>
            plugin.enabled &&
            plugin.manifest.settingsContributions.isNotEmpty &&
            plugin.manifest.permissions.contains('settings.registerField'))
        .toList(growable: false);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تنظیمات افزونه‌ها'),
          actions: [
            IconButton(
              tooltip: 'بارگذاری دوباره',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.extension, color: Color(0xFF62D7C4)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'این تنظیمات را خود افزونه‌ها معرفی می‌کنند. مقدارها در میزبان ذخیره می‌شوند و پس از به‌روزرسانی امضاشده افزونه باقی می‌مانند.',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent)),
                      ),
                    if (plugins.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(18),
                          child: Text('افزونه فعال با تنظیمات قابل نمایش وجود ندارد.'),
                        ),
                      ),
                    for (final plugin in plugins)
                      Card(
                        margin: const EdgeInsets.only(top: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.tune, color: Color(0xFF62D7C4)),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      plugin.manifest.name,
                                      style: Theme.of(context).textTheme.titleMedium,
                                    ),
                                  ),
                                  Text(
                                    'v${plugin.manifest.version}',
                                    style: Theme.of(context).textTheme.labelSmall,
                                  ),
                                ],
                              ),
                              const Divider(height: 24),
                              for (final field in plugin.manifest.settingsContributions)
                                _field(plugin.manifest.id, field),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
