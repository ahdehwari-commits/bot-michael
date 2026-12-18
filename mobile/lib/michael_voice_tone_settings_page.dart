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
  bool _enabled = false;
  bool _formant = true;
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
      _formant = widget.service.formantPreserve;
      _loading = false;
    });
  }

  Future<void> _save() async {
    await widget.service.update(
      enabled: _enabled,
      semitones: _semitones,
      formantPreserve: _formant,
    );
  }

  String get _toneLabel {
    if (_semitones.abs() < 0.01) return 'صدای طبیعی';
    final direction = _semitones > 0 ? 'زیرتر' : 'بم‌تر';
    return '${_semitones.abs().toStringAsFixed(1)} نیم‌پرده $direction';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('استودیوی تغییر تُن صدای مایکل')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('فعال‌سازی تغییر تُن صدا'),
                    subtitle: const Text(
                      'پردازش آفلاین صدای تولیدشده توسط موتورهای گفتار',
                    ),
                    value: _enabled,
                    onChanged: (value) async {
                      setState(() => _enabled = value);
                      await _save();
                    },
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _toneLabel,
                    style: Theme.of(context).textTheme.titleLarge,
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
                    onChangeEnd: (_) => _save(),
                  ),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('بم‌تر  −۱۲'),
                      Text('طبیعی  ۰'),
                      Text('زیرتر  +۱۲'),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('حفظ طنین طبیعی صدای انسان'),
                    subtitle: const Text(
                      'برای جلوگیری از حالت صدای کارتونی هنگام زیر یا بم کردن',
                    ),
                    value: _formant,
                    onChanged: _enabled
                        ? (value) async {
                            setState(() => _formant = value);
                            await _save();
                          }
                        : null,
                  ),
                  const SizedBox(height: 18),
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'این افکت سرعت و زمان صحبت را عمداً تغییر نمی‌دهد. '
                        'وقتی فعال باشد، خروجی WAV موتور گفتار قبل از پخش '
                        'به‌صورت محلی پردازش می‌شود. برای بازگشت به صدای اصلی، '
                        'افکت را خاموش کن یا مقدار را روی صفر بگذار.',
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
