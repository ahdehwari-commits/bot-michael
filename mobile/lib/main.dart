import 'package:flutter/material.dart';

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

class MichaelHomePage extends StatelessWidget {
  const MichaelHomePage({super.key});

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
          children: const [
            _ConnectionCard(),
            SizedBox(height: 16),
            _SafetyCard(),
            SizedBox(height: 16),
            _RobotControlsPreview(),
          ],
        ),
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ارتباط با کنترلر',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.bluetooth_searching, color: Colors.orange),
              title: Text('بلوتوث هنوز پیکربندی نشده'),
              subtitle: Text(
                'ابتدا باید مشخصات ورودی فرمان و پروفایل ارتباطی کنترلر سما آریانیک تأیید شود.',
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'این نسخه هیچ فرمانی به موتور یا بازوی ربات ارسال نمی‌کند.',
              style: TextStyle(color: Colors.orangeAccent),
            ),
          ],
        ),
      ),
    );
  }
}

class _SafetyCard extends StatelessWidget {
  const _SafetyCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ایمنی', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'تا زمان شناسایی دقیق سیم‌بندی و ورودی‌های کنترلر، کنترل موتورها غیرفعال است. توقف اضطراری باید مستقل از اینترنت و هوش مصنوعی طراحی شود.',
            ),
          ],
        ),
      ),
    );
  }
}

class _RobotControlsPreview extends StatelessWidget {
  const _RobotControlsPreview();

  @override
  Widget build(BuildContext context) {
    final commands = ['جلو', 'عقب', 'چپ', 'راست', 'توقف', 'بازو بالا', 'بازو پایین'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('فرمان‌ها (پیش‌نمایش)',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'دکمه‌های زیر صرفاً برای نمایش چیدمان رابط هستند و هنوز فعال نیستند.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final command in commands)
                  OutlinedButton(
                    onPressed: null,
                    child: Text(command),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
