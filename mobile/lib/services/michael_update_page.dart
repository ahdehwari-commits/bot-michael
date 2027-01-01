import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'michael_update_metadata.dart';
import 'michael_update_download.dart';
import 'michael_delta.dart';

class MichaelUpdatePage extends StatefulWidget {
  const MichaelUpdatePage({super.key});
  @override
  State<MichaelUpdatePage> createState() => _MichaelUpdatePageState();
}

class _MichaelUpdatePageState extends State<MichaelUpdatePage> {
  static const channel = MethodChannel('michael/update');
  final url = TextEditingController(text: 'https://github.com/ahdehwari-commits/bot-michael/releases/latest/download/michael-update.json');
  bool busy = false;
  bool staged = false;
  String status = 'برای بررسی نسخهٔ جدید مایکل آماده است.';
  MichaelUpdateMetadata? metadata;
  int? installed;
  String? installedAbi;
  double? progress;
  int downloadedBytes = 0;
  int? downloadTotalBytes;

  String _formatDownloadBytes(int bytes) =>
      (bytes / (1024 * 1024)).toStringAsFixed(1);

  void _updateDownloadProgress(int received, int? total) {
    if (!mounted) return;
    setState(() {
      downloadedBytes = received;
      downloadTotalBytes = total;
      progress = total == null || total <= 0 ? null : received / total;
    });
  }

  @override
  void initState() {
    super.initState();
    _version();
  }

  Future<void> _version() async {
    try {
      final values = await Future.wait<Object?>([
        channel.invokeMethod<int>('version'),
        channel.invokeMethod<String>('supportedAbi'),
      ]);
      final v = values[0] as int?;
      final abi = values[1] as String?;
      if (v == null || abi == null) throw StateError('نسخه یا معماری دستگاه مشخص نیست');
      if (mounted) setState(() { installed = v; installedAbi = abi; });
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
    setState(() { busy = true; metadata = null; staged = false; });
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      var currentUri = uri;
      late HttpClientResponse res;
      for (var redirects = 0; ; redirects++) {
        final req = await client.getUrl(currentUri).timeout(const Duration(seconds: 20));
        req.followRedirects = false;
        res = await req.close().timeout(const Duration(seconds: 20));
        if (![301, 302, 303, 307, 308].contains(res.statusCode)) break;
        final location = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        if (redirects >= 5 || location == null) {
          throw const FormatException('نشانی بروزرسانی نامعتبر است.');
        }
        final next = currentUri.resolve(location);
        if (next.scheme != 'https' || next.host.isEmpty ||
            next.userInfo.isNotEmpty || next.hasFragment) {
          throw const FormatException('مسیر تغییرمسیر ناامن است.');
        }
        currentUri = next;
      }
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw HttpException('HTTP ${res.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in res.timeout(const Duration(seconds: 20))) {
        bytes.addAll(chunk);
        if (bytes.length > 65536) throw const FormatException('Metadata too large');
      }
      if (installed == null || installedAbi == null) {
        throw StateError('نسخه یا معماری دستگاه هنوز مشخص نشده است');
      }
      final m = MichaelUpdateMetadata.parse(
          jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
          abi: installedAbi);
      if (mounted) setState(() {
        metadata = m.isNewerThan(installed!) ? m : null;
        status = metadata == null
            ? 'نسخه جدیدتر موجود نیست.'
            : 'نسخه ${m.versionName} آماده دریافت است. ${m.hasDelta ? "بسته تفاضلی کم‌حجم‌تر موجود است." : "بسته کامل موجود است."}';
      });
    } catch (e) { report('بررسی ناموفق: $e'); }
    finally { client.close(force: true); if (mounted) setState(() => busy = false); }
  }

  Future<void> download() async {
    final m = metadata;
    if (m == null || busy) return;
    setState(() { busy = true; progress = 0; downloadedBytes = 0; downloadTotalBytes = m.hasDelta ? m.deltaSize : m.apkSize; staged = false; });
    final downloader = MichaelUpdateDownload();
    File? target;
    File? patch;
    Directory? stagingDirectory;
    try {
      // Android's native stageUpdate handler reads from Context.cacheDir.
      // getTemporaryDirectory() maps to that same cacheDir on Android; using
      // applicationSupportDirectory here makes the native path check reject
      // every otherwise-valid downloaded APK (full and reconstructed delta).
      final dir = await getTemporaryDirectory();
      stagingDirectory = Directory('${dir.path}/michael-staging');
      await stagingDirectory.create(recursive: true);
      target = File('${stagingDirectory.path}/michael-update.apk');
      patch = File('${stagingDirectory.path}/michael-update.mdel');
      for (final file in [target, patch]) {
        if (await file.exists()) await file.delete();
      }
      var usedDelta = false;
      var deltaTransferInProgress = false;
      if (m.hasDelta) {
        try {
          report('در حال بررسی نسخه پایه و دریافت بسته تفاضلی...');
          if (m.baseVersionCode != installed) {
            throw StateError('نسخه نصب‌شده با نسخه پایه بسته تفاضلی یکسان نیست.');
          }
          final basePath = await channel.invokeMethod<String>('installedApkPath');
          if (basePath == null || basePath.isEmpty) {
            throw StateError('نسخه پایه نصب‌شده در دسترس نیست');
          }
          final base = File(basePath);
          // Network failures must escape to the outer handler so .part survives
          // and the next attempt resumes this same delta instead of silently
          // switching to a full APK download.
          deltaTransferInProgress = true;
          await downloader.downloadUri(m.deltaUri!, m.deltaSha256!, patch,
              maxBytes: m.deltaSize, onProgress: (n, total) {
            _updateDownloadProgress(n, total);
          });
          deltaTransferInProgress = false;
          report('بسته تفاضلی دریافت شد؛ در حال بازسازی APK...');
          try {
            await MichaelDelta.apply(base, patch, target,
                baseSha256: m.baseSha256!,
                targetSha256: m.sha256,
                targetSize: m.targetSize!);
            usedDelta = true;
          } catch (_) {
            if (await patch.exists()) await patch.delete();
            if (await File('${patch.path}.part').exists()) {
              await File('${patch.path}.part').delete();
            }
            if (await File('${patch.path}.part.json').exists()) {
              await File('${patch.path}.part.json').delete();
            }
            if (await target.exists()) await target.delete();
            report('بسته تفاضلی قابل استفاده نبود؛ دریافت کامل جایگزین آغاز می‌شود.');
          }
        } catch (_) {
          if (deltaTransferInProgress) rethrow;
          if (await patch.exists()) await patch.delete();
          if (await target.exists()) await target.delete();
          report('نسخه پایه با بسته تفاضلی سازگار نیست؛ دریافت کامل جایگزین آغاز می‌شود.');
        }
      }
      if (!usedDelta) {
        await downloader.download(m, target, onProgress: (n, total) {
          _updateDownloadProgress(n, total);
        });
      }
      await channel.invokeMethod<bool>('stageUpdate', {'path': target.path});
      staged = true;
      report(usedDelta
          ? 'بسته تفاضلی بازسازی و SHA-256 آن تأیید شد؛ آماده نصب است.'
          : 'APK کامل دریافت و SHA-256 آن تأیید شد؛ آماده نصب است.');
    } catch (e) {
      report('دریافت یا بازسازی ناموفق: $e');
    } finally {
      // Keep the persistent staging directory on failure: the downloader's
      // .part and .part.json files are the durable resume checkpoint.
      // A successfully staged update no longer needs its temporary artifacts.
      if (staged && stagingDirectory != null && await stagingDirectory.exists()) {
        try { await stagingDirectory.delete(recursive: true); } catch (_) {}
      }
      for (final file in [target, patch]) {
        if (file != null && await file.exists()) {
          try { await file.delete(); } catch (_) {}
        }
      }
      downloader.close();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> install() async {
    final m = metadata;
    if (m == null || busy || !staged) return;
    setState(() => busy = true);
    try {
      final result = await channel.invokeMethod<String>(
          'install', {'versionCode': m.versionCode});
      report(result == 'permission'
          ? 'اجازه نصب را فعال کن و دوباره نصب را بزن.'
          : 'پنجره نصب اندروید باز شد؛ نصب را خودت تأیید کن.');
    } catch (e) { report('نصب انجام نشد: $e'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override
  void dispose() { url.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('بروزرسان داخلی')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('نسخه نصب‌شده: ${installed ?? "نامشخص"}  |  معماری: ${installedAbi ?? "نامشخص"}'),
      TextField(controller: url, enabled: !busy, keyboardType: TextInputType.url,
        decoration: const InputDecoration(labelText: 'نشانی فایل اطلاعات بروزرسان'),
        onChanged: (_) { if (metadata != null) setState(() { metadata = null; staged = false; }); }),
      const SizedBox(height: 12),
      FilledButton(onPressed: busy || installed == null || installedAbi == null ? null : check, child: const Text('بررسی نسخه')),
      if (busy) ...[
        LinearProgressIndicator(value: progress),
        const SizedBox(height: 6),
        Text(
          _formatDownloadBytes(downloadedBytes) + ' MB / ' +
          (downloadTotalBytes == null ? 'نامشخص' : _formatDownloadBytes(downloadTotalBytes!) + ' MB') +
          (progress == null ? '' : '  ·  ' + (progress!.clamp(0.0, 1.0) * 100).round().toString() + '٪'),
          textAlign: TextAlign.center,
        ),
      ],
      Text(status),
      if (metadata != null) ...[
        Text('حجم بسته کامل: ${metadata!.apkSize == null ? "نامشخص" : (metadata!.apkSize! / (1024 * 1024)).toStringAsFixed(1) + " MB"}'),
        if (metadata!.hasDelta)
          Text('حجم بسته تفاضلی: ${(metadata!.deltaSize! / (1024 * 1024)).toStringAsFixed(1)} MB'),
        FilledButton(onPressed: busy ? null : download,
            child: Text(metadata!.hasDelta ? 'دریافت بروزرسان تفاضلی' : 'دریافت APK کامل')),
        OutlinedButton(onPressed: busy || !staged ? null : install,
            child: const Text('نصب نسخه دریافت‌شده')),
      ],
      const Text('فقط فایل امضاشده با گواهی همین برنامه پذیرفته می‌شود؛ نصب با تأیید شما انجام می‌شود.'),
    ]),
  );
}
