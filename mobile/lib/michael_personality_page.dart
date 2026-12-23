import 'package:flutter/material.dart';
import 'michael_personality_profile.dart';

class MichaelPersonalityPage extends StatefulWidget {
  final MichaelPersonalityProfile initial;
  const MichaelPersonalityPage({super.key, required this.initial});

  @override
  State<MichaelPersonalityPage> createState() => _MichaelPersonalityPageState();
}

class _MichaelPersonalityPageState extends State<MichaelPersonalityPage> {
  late final TextEditingController _name;
  late String _tone, _detail;
  late double _warmth, _creativity;

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    _name = TextEditingController(text: p.name);
    _tone = p.tone;
    _detail = p.detail;
    _warmth = p.warmth;
    _creativity = p.creativity;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    Navigator.of(context).pop(MichaelPersonalityProfile(
      name: _name.text.trim().isEmpty ? 'مایکل' : _name.text.trim(),
      tone: _tone, detail: _detail, warmth: _warmth, creativity: _creativity,
    ));
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('شخصیت مایکل')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'نام شخصیت')),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          value: _tone,
          decoration: const InputDecoration(labelText: 'لحن'),
          items: MichaelPersonalityProfile.tones.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
          onChanged: (v) { if (v != null) setState(() => _tone = v); },
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          value: _detail,
          decoration: const InputDecoration(labelText: 'جزئیات پاسخ'),
          items: MichaelPersonalityProfile.details.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
          onChanged: (v) { if (v != null) setState(() => _detail = v); },
        ),
        const SizedBox(height: 16),
        Text('گرمی لحن: ${(_warmth * 100).round()}٪'),
        Slider(value: _warmth, onChanged: (v) => setState(() => _warmth = v)),
        Text('خلاقیت: ${(_creativity * 100).round()}٪'),
        Slider(value: _creativity, onChanged: (v) => setState(() => _creativity = v)),
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('ذخیره شخصیت')),
      ]),
    ),
  );
}
