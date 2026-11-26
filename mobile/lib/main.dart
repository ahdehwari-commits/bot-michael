import 'package:flutter/material.dart';

import 'services/michael_ai_client.dart';
import 'services/michael_voice_service.dart';
import 'services/robot_command_parser.dart';

void main() {
  runApp(const MichaelApp());
}

class MichaelApp extends StatelessWidget {
  const MichaelApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مایکل',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4DA3FF),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0B1220),
        useMaterial3: true,
      ),
      home: const MichaelHomePage(),
    );
  }
}

class MichaelHomePage extends StatefulWidget {
  const MichaelHomePage({super.key});

  @override
  State<MichaelHomePage> createState() => _MichaelHomePageState();
}

class _MichaelHomePageState extends State<MichaelHomePage> {
  final MichaelVoiceService _voice = MichaelVoiceService();
  final MichaelAiClient _ai = MichaelAiClient();
  final TextEditingController _message = TextEditingController();

  bool _recording = false;
  bool _busy = false;
  bool _voiceRepliesEnabled = true;

  Future<void> _speakAnswer(String text) async {
    if (_voiceRepliesEnabled) await _voice.speak(text);
  }
  String _status = 'آماده';
  String _transcript = '';
  String _answer = '';

  @override
  void initState() {
    super.initState();
    _voice.initialize();
  }

  @override
  void dispose() {
    _message.dispose();
    _voice.dispose();
    super.dispose();
  }

  Future<void> _startRecording() async {
    try {
      await _voice.initialize();
      await _voice.speak('بله، گوش می‌کنم');
      await _voice.startListening();
      if (!mounted) return;
      setState(() {
        _recording = true;
        _status = 'در حال گوش دادن؛ صحبت کن';
        _transcript = '';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا در میکروفون: $error');
    }
  }

  Future<void> _stopAndProcess() async {
    setState(() {
      _recording = false;
      _busy = true;
      _status = 'در حال تبدیل صدا به متن...';
    });
    try {
      final text = await _voice.stopAndTranscribe();
      if (!mounted) return;
      setState(() => _transcript = text);

      if (text.isEmpty) {
        setState(() => _status = 'صدایی تشخیص داده نشد');
        return;
      }

      final command = MichaelCommandParser.parse(text);
      if (command != null) {
        final response = command.type == MichaelCommandType.stop
            ? 'فرمان توقف شناسایی شد؛ اما اتصال سخت‌افزار هنوز فعال نیست.'
            : 'فرمان حرکتی شناسایی شد؛ هنوز به کنترلر وصل نیستم و هیچ حرکتی انجام نشده است.';
        setState(() {
          _answer = response;
          _status = 'فرمان محلی شناسایی شد؛ اجرا غیرفعال است';
        });
        await _speakAnswer(response);
      } else {
        setState(() => _status = 'در حال پرسیدن از هوش مصنوعی...');
        final response = await _ai.ask(text);
        if (!mounted) return;
        setState(() {
          _answer = response;
          _status = 'پاسخ دریافت شد';
        });
        await _speakAnswer(response);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendText() async {
    final text = _message.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _status = 'در حال ارتباط با هوش مصنوعی...';
      _transcript = text;
    });
    try {
      final response = await _ai.ask(text);
      if (!mounted) return;
      setState(() {
        _answer = response;
        _status = 'پاسخ دریافت شد';
      });
      await _speakAnswer(response);
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'خطا: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('مایکل'),
              Text(
                'برنامه همراه ربات',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
              ),
            ],
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _panel(
              title: 'وضعیت ارتباط',
              child: const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.bluetooth_searching, color: Colors.orange),
                title: Text('کنترلر هنوز متصل نیست'),
                subtitle: Text(
                  'پروفایل و ورودی‌های فرمان کنترلر سما آریانیک باید تأیید شوند.',
                ),
              ),
            ),
            const SizedBox(height: 12),
            _panel(
              title: 'کنترل شنیدن و صدای مایکل',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _voiceRepliesEnabled,
                    onChanged: (value) => setState(() {
                      _voiceRepliesEnabled = value;
                      _status = value
                          ? 'صدای پاسخ مایکل روشن شد'
                          : 'صدای پاسخ مایکل خاموش شد؛ پاسخ‌ها متنی می‌مانند';
                    }),
                    title: const Text('پخش صدای پاسخ'),
                    subtitle: Text(_voiceRepliesEnabled
                        ? 'مایکل پاسخ‌ها را با صدای فارسی می‌خواند'
                        : 'مایکل پاسخ می‌دهد، اما فقط به‌صورت متنی'),
                    secondary: Icon(_voiceRepliesEnabled
                        ? Icons.volume_up
                        : Icons.volume_off),
                  ),
                  const Divider(),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.hearing, color: Colors.orange),
                    title: Text('آماده‌باش با کلمه «مایکل»'),
                    subtitle: Text(
                      'موتور تشخیص کلمه بیدارباش محلی هنوز به برنامه اضافه نشده؛ این گزینه تا آماده‌شدن و آزمایش آن فعال نمی‌شود.',
                    ),
                  ),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.mic_off, color: Colors.white70),
                    title: Text('قطع کامل شنیدن'),
                    subtitle: Text(
                      'در نسخه فعلی، ضبط فقط با دکمه «شروع صحبت» آغاز می‌شود و با «پایان و پردازش» متوقف می‌شود. شنود دائمی پس‌زمینه فعال نیست.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _panel(
              title: 'فرمان صوتی فارسی',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_status),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: (_recording || _busy) ? null : _startRecording,
                        icon: const Icon(Icons.mic),
                        label: const Text('شروع صحبت'),
                      ),
                      OutlinedButton.icon(
                        onPressed: (!_recording || _busy) ? null : _stopAndProcess,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('پایان و پردازش'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'ضبط فقط با فشردن دکمه شروع می‌شود؛ هیچ شنود دائمی یا ضبط پنهانی انجام نمی‌شود.',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  if (_transcript.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('متن تشخیص‌داده‌شده',
                        style: TextStyle(color: Colors.lightBlueAccent)),
                    Text(_transcript),
                  ],
                  if (_answer.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('پاسخ مایکل',
                        style: TextStyle(color: Colors.lightBlueAccent)),
                    Text(_answer),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            _panel(
              title: 'گفت‌وگوی متنی با هوش',
              child: Column(
                children: [
                  TextField(
                    controller: _message,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'مثلاً مایکل، خودت را معرفی کن',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _sendText,
                      icon: const Icon(Icons.send),
                      label: const Text('ارسال به هوش'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _panel(
              title: 'ایمنی سخت‌افزار',
              child: const Text(
                'این نسخه می‌تواند صدا را به متن تبدیل کند و با هوش گفت‌وگو کند. فرمان‌های حرکتی فقط شناسایی می‌شوند و هنوز اجرا نمی‌شوند. توقف اضطراری در نسخه سخت‌افزاری باید مستقل از اینترنت و هوش مصنوعی باشد.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _panel({required String title, required Widget child}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}
