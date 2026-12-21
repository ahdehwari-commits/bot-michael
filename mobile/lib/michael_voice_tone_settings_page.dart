import 'package:flutter/material.dart';

import 'services/michael_voice_tone_service.dart';

class MichaelVoiceToneSettingsPage extends StatefulWidget {
  const MichaelVoiceToneSettingsPage({super.key, required this.service});

  final MichaelVoiceToneService service;

  @override
  State<MichaelVoiceToneSettingsPage> createState() =>
      _MichaelVoiceToneSettingsPageState();
}

class _MichaelVoiceToneSettingsPageState
    extends State<MichaelVoiceToneSettingsPage> {
  bool _loading = true;
  bool _saving = false;
  bool _enabled = false;
  bool _preserveFormants = true;
  double _semitones = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await widget.service.initialize();
    if (!mounted) return;
    setState(() {
      _enabled = widget.service.enabled;
      _semitones = widget.service.semitones;
      _preserveFormants = widget.service.preserveFormants;
      _loading = false;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.service.update(
        enabled: _enabled,
        semitones: _semitones,
        preserveFormants: _preserveFormants,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تنظیمات تغییر تن صدا ذخیره شد.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ذخیره تنظیمات ناموفق بود: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String get _toneLabel {
    if (_semitones.abs() < 0.01) return 'صدای طبیعی';
    final direction = _semitones > 0 ? 'زیرتر' : 'بم‌تر';
    return '${_semitones.abs().toStringAsFixed(1)} نیم‌پرده $direction';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('آزمایشگاه تن صدای مایکل')),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'تغییر زیر و بمی صدا',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'پردازش در خود گوشی و به‌صورت آفلاین انجام می‌شود. سرعت صحبت‌کردن ثابت می‌ماند و حفظ فرمَنت برای طبیعی‌تر ماندن رنگ صدای انسان در نظر گرفته شده است.',
                      style: TextStyle(color: Colors.white70, height: 1.5),
                    ),
                    const Divider(height: 28),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('فعال‌سازی تغییر تن صدا'),
                      subtitle: const Text('خاموش باشد، صدای اصلی بدون تغییر پخش می‌شود.'),
                      value: _enabled,
                      onChanged: (value) => setState(() => _enabled = value),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: Text(
                        _toneLabel,
                        style: const TextStyle(
                          color: Color(0xFF62D7C4),
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Slider(
                      value: _semitones,
                      min: -12,
                      max: 12,
                      divisions: 48,
                      label: _semitones.toStringAsFixed(1),
                      onChanged: _enabled
                          ? (value) => setState(() => _semitones = value)
                          : null,
                    ),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('۱۲ نیم‌پرده بم‌تر'),
                        Text('طبیعی'),
                        Text('۱۲ نیم‌پرده زیرتر'),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('حفظ فرمَنت صدا'),
                      subtitle: const Text('برای جلوگیری از صدای مصنوعی و کارتونی'),
                      value: _preserveFormants,
                      onChanged: _enabled
                          ? (value) => setState(() => _preserveFormants = value)
                          : null,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2)
                              )
                            : const Icon(Icons.save_outlined),
                        label: const Text('ذخیره تنظیمات'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(15),
                child: Text(
                  'اتصال فعلی: صدای آفلاین Piper (Ganji، Amir و Gyro). موتور پردازش در هستهٔ مایکل قرار دارد و ورودی آن WAV است؛ اتصال خروجی موتورهای دیگر مثل Google TTS به همین مسیر پردازش، مرحلهٔ جداگانهٔ بعدی است.',
                  style: TextStyle(color: Colors.white70, height: 1.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
