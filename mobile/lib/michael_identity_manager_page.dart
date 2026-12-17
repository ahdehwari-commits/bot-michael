import 'package:flutter/material.dart';

import 'plugins/michael_plugin_platform.dart';
import 'services/michael_identity_service.dart';

class MichaelIdentityManagerPage extends StatefulWidget {
  const MichaelIdentityManagerPage({super.key, required this.platform});

  final MichaelPluginPlatform platform;

  @override
  State<MichaelIdentityManagerPage> createState() =>
      _MichaelIdentityManagerPageState();
}

class _MichaelIdentityManagerPageState
    extends State<MichaelIdentityManagerPage> {
  final MichaelIdentityStore _store = MichaelIdentityStore();
  MichaelIdentityProfile _active = MichaelIdentityProfile.defaults();
  String? _selectedPluginId;
  bool _loading = true;
  bool _working = false;
  String _status = 'در حال خواندن شخصیت فعال...';

  List<MichaelManagedPlugin> get _personaPlugins => widget.platform.plugins
      .where((plugin) =>
          plugin.enabled &&
          plugin.manifest.permissions.contains('identity.profile.apply'))
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final profile = await _store.load();
      if (!mounted) return;
      setState(() {
        _active = profile;
        _loading = false;
        _status = 'شخصیت فعال بارگذاری شد.';
        final plugins = _personaPlugins;
        _selectedPluginId = plugins.any(
          (plugin) => plugin.manifest.id == _selectedPluginId,
        ) ? _selectedPluginId : (plugins.isEmpty ? null : plugins.first.manifest.id);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _status = 'خواندن شخصیت ناموفق بود: $error';
      });
    }
  }

  Future<void> _activate() async {
    final pluginId = _selectedPluginId;
    if (pluginId == null || _working) return;
    setState(() {
      _working = true;
      _status = 'در حال اعتبارسنجی بسته و فعال‌سازی شخصیت...';
    });
    try {
      final profile = await widget.platform.activateIdentityProfile(pluginId);
      if (!mounted) return;
      setState(() {
        _active = profile;
        _status = 'شخصیت «${profile.name}» فعال شد.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('شخصیت ${profile.name} فعال شد')),
      );
    } catch (error) {
      if (mounted) setState(() => _status = 'فعال‌سازی انجام نشد: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _reset() async {
    if (_working) return;
    setState(() {
      _working = true;
      _status = 'در حال بازگرداندن شخصیت اصلی...';
    });
    try {
      await widget.platform.resetIdentityProfile();
      _store.invalidateCache();
      final profile = await _store.load();
      if (!mounted) return;
      setState(() {
        _active = profile;
        _status = 'شخصیت اصلی مایکل بازیابی شد.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'بازیابی ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plugins = _personaPlugins;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('هویت و شخصیت مایکل')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.face_retouching_natural,
                              size: 32, color: Color(0xFF62D7C4)),
                          const SizedBox(height: 12),
                          Text(_active.name,
                              style: Theme.of(context).textTheme.headlineSmall),
                          const SizedBox(height: 4),
                          Text(_active.role),
                          const Divider(height: 24),
                          _detail('شناسه', _active.id),
                          _detail('زبان', _active.language),
                          _detail('لحن', _active.tone),
                          _detail('سبک پاسخ', _active.answerStyle),
                          _detail('عبارت بیدارباش ثبت‌شده', _active.wakePhrase),
                          _detail('موتور صدای ترجیحی', _active.preferredVoiceEngine),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('فعال‌سازی شخصیت از افزونه',
                              style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 8),
                          const Text(
                            'فقط افزونه‌های فعال دارای مجوز هویت نمایش داده می‌شوند. میزبان امضای بسته، checksum فایل و ساختار پروفایل را پیش از ذخیره بررسی می‌کند.',
                          ),
                          const SizedBox(height: 12),
                          if (plugins.isEmpty)
                            const Text(
                              'افزونهٔ شخصیت سازگار نصب و فعال نیست.',
                              style: TextStyle(color: Colors.white60),
                            )
                          else ...[
                            DropdownButtonFormField<String>(
                              value: _selectedPluginId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                  labelText: 'افزونهٔ شخصیت'),
                              items: plugins
                                  .map((plugin) => DropdownMenuItem(
                                        value: plugin.manifest.id,
                                        child: Text(plugin.manifest.name,
                                            overflow: TextOverflow.ellipsis),
                                      ))
                                  .toList(growable: false),
                              onChanged: _working
                                  ? null
                                  : (value) => setState(
                                      () => _selectedPluginId = value),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: _working ? null : _activate,
                                icon: const Icon(Icons.check_circle_outline),
                                label: const Text('فعال‌کردن شخصیت انتخاب‌شده'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _working ? null : _reset,
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('بازگرداندن شخصیت اصلی مایکل'),
                  ),
                  const SizedBox(height: 12),
                  if (_working) const LinearProgressIndicator(),
                  Text(_status,
                      style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 12),
                  const Text(
                    'توجه: تغییر نام و متن شخصیت داده‌محور است. تغییر واقعی موتور بیدارباش یا صدای نصب‌شده فقط وقتی عملی است که موتور و بستهٔ مربوط روی دستگاه پشتیبانی شوند. شخصیت اجازهٔ تغییر سیاست آفلاین، دسترسی‌ها یا ایمنی را ندارد.',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _detail(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
                child: Text(label,
                    style: const TextStyle(color: Colors.white60))),
            const SizedBox(width: 12),
            Flexible(
                child: Text(value,
                    textAlign: TextAlign.left,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
          ],
        ),
      );
}
