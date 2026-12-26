import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'michael_update_metadata.dart';
import 'michael_update_download.dart';

class MichaelUpdatePage extends StatefulWidget {
  const MichaelUpdatePage({super.key});
  @override
  State<MichaelUpdatePage> createState() => _MichaelUpdatePageState();
}

class _MichaelUpdatePageState extends State<MichaelUpdatePage> {
  static const channel = MethodChannel('michael/update');
  final url = TextEditingController();
  bool busy = false;
  String status = 'نشانی HTTPS فایل michael-update.json را وارد کن.';
  MichaelUpdateMetadata? metadata;
  int? installed;
  double? progress;
  @override
  void initState() {
    super.initState();
    _version();
  }
  Future<void> _version() async {
    try {
      final v = await channel.invokeMethod<int>('version');
      if (mounted) setState(() => installed = v);
    } catch (e) {
      if (mounted) setState(() => status = 'خواندن نسخه ناموفق: $e');
    }
  }
  void report(String s) { if (mounted) setState(() => status = s); }
  Future<void> check() async {
    if (busy) return;
    final uri = Uri.tryParse(url.text.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasFragment) {
      report('نشانی HTTPS معتبر لازم است.'); return;
    }
    setState(() { busy = true; metadata = null; });
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(uri);
      req.followRedirects = false;
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final bytes = <int>[];
      await for (final chunk in res.timeout(const Duration(seconds: 20))) {
        bytes.addAll(chunk);
        if (bytes.length > 65536) throw const FormatException('Metadata too large');
      }
      final m = MichaelUpdateMetadata.parse(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
      if (installed == null) throw StateError('نسخه نصب شده مشخص نیست');
      if (mounted) setState(() {
        metadata = m.isNewerThan(installed!) ? m : null;
        status = metadata == null ? 'نسخه جدیدتر موجود نیست.' : 'نسخه ${m.versionName} آماده دریافت است.';
      });
    } catch (e) { report('بررسی ناموفق: $e'); }
    finally { client.close(force: true); if (mounted) setState(() => busy = false); }
  }
  Future<void> download() async {
    final m = metadata;
    if (m == null || busy) return;
    setState(() { busy = true; progress = 0; });
    final downloader = MichaelUpdateDownload();
    try {
      final dir = await getTemporaryDirectory();
      final target = File('${dir.path}/michael-update.apk');
      // Remove only our previous cached update, never application data.
      if (await target.exists()) await target.delete();
      final part = File('${target.path}.part');
      if (await part.exists()) await part.delete();
      await downloader.download(m, target, onProgress: (n, total) {
        if (mounted) setState(() => progress = total == null || total == 0 ? null : n / total);
      });
      report('دریافت کامل شد؛ برای نصب، تأیید کن.');
    } catch (e) { report('دریافت ناموفق: $e'); }
    finally { downloader.close(); if (mounted) setState(() => busy = false); }
  }
  Future<void> install() async {
    final m = metadata;
    if (m == null || busy) return;
    try {
      final result = await channel.invokeMethod<String>('install', {'versionCode': m.versionCode});
      report(result == 'permission' ? 'اجازه نصب را فعال کن و دوباره نصب را بزن.' : 'پنجره نصب اندروید باز شد.');
    } catch (e) { report('نصب انجام نشد: $e'); }
  }
  @override
  void dispose() { url.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('بروزرسان داخلی')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('نسخه نصب‌شده: ${installed ?? "نامشخص"}'),
      TextField(controller: url, enabled: !busy, keyboardType: TextInputType.url,
        decoration: const InputDecoration(labelText: 'نشانی فایل اطلاعات بروزرسان'),
        onChanged: (_) { if (metadata != null) setState(() => metadata = null); }),
      const SizedBox(height: 12),
      FilledButton(onPressed: busy ? null : check, child: const Text('بررسی نسخه')),
      if (busy) LinearProgressIndicator(value: progress),
      Text(status),
      if (metadata != null) ...[
        FilledButton(onPressed: busy ? null : download, child: const Text('دریافت APK')),
        OutlinedButton(onPressed: busy ? null : install, child: const Text('نصب نسخه دریافت‌شده')),
      ],
      const Text('نصب فقط با تأیید شما و پس از بررسی شناسه برنامه، نسخه و امضای یکسان انجام می‌شود.'),
    ]),
  );
}
