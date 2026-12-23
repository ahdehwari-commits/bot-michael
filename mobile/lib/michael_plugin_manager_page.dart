import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;

import 'plugins/michael_plugin_manifest.dart';
import 'plugins/michael_development_bundle_installer.dart';
import 'plugins/michael_plugin_platform.dart';

class MichaelPluginManagerPage extends StatefulWidget {
  const MichaelPluginManagerPage({super.key, required this.platform});

  final MichaelPluginPlatform platform;

  @override
  State<MichaelPluginManagerPage> createState() => _MichaelPluginManagerPageState();
}

class _MichaelPluginManagerPageState extends State<MichaelPluginManagerPage> {
  final TextEditingController _publicKey = TextEditingController();
  final MichaelDevelopmentBundleInstaller _developmentInstaller = MichaelDevelopmentBundleInstaller();
  Uint8List? _developmentBundleBytes;
  String? _developmentBundleName;
  Uint8List? _packageBytes;
  String? _packageName;
  String? _keyFileName;
  String _status = 'بسته افزونه با پسوند .mplugin را انتخاب کن.';
  bool _busy = false;
  String _publisherFingerprint = '';
  String _packageReview = '';

  Uint8List _decodePublicKey(String value) {
    final normalized = value.trim().replaceAll(RegExp(r'\s+'), '');
    if (RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(normalized)) {
      return Uint8List.fromList(List.generate(
        32,
        (index) => int.parse(
          normalized.substring(index * 2, index * 2 + 2),
          radix: 16,
        ),
      ));
    }
    final decoded = Uint8List.fromList(base64.decode(normalized));
    if (decoded.length != 32) {
      throw const FormatException('کلید عمومی Ed25519 باید دقیقاً ۳۲ بایت باشد.');
    }
    return decoded;
  }

  String _fingerprintFor(String value) {
    final bytes = _decodePublicKey(value);
    return sha256.convert(bytes).toString().toUpperCase();
  }

  void _updateFingerprint(String value) {
    try {
      final fingerprint = _fingerprintFor(value);
      if (mounted) setState(() => _publisherFingerprint = fingerprint);
    } catch (_) {
      if (mounted) setState(() => _publisherFingerprint = '');
    }
  }

  String _buildPackageReview(MichaelPluginManifest manifest) {
    final requiredHardware = manifest.hardware.requiredCapabilities.toList()..sort();
    final optionalHardware = manifest.hardware.optionalCapabilities.toList()..sort();
    final platforms = manifest.platforms.entries
        .map((entry) => '${entry.key}: ${entry.value.name}')
        .join('، ');
    final commands = manifest.commands
        .map((command) => '${command.id}: ${command.phrases.join(' / ')}')
        .join('\n');
    return [
      'بازبینی پیش از نصب',
      'نام: ${manifest.name} · نسخه: ${manifest.version}',
      'ناشر: ${manifest.publisherId} · شناسه کلید: ${manifest.publisherKeyId}',
      'حداقل نسخه مایکل: ${manifest.minHostVersion}${manifest.maxHostVersion == null ? ' به بالا' : ' تا ${manifest.maxHostVersion}'}',
      'حداقل Host API: ${manifest.minHostApi}${manifest.maxHostApi == null ? ' به بالا' : ' تا ${manifest.maxHostApi}'}',
      'پلتفرم‌ها: ${platforms.isEmpty ? 'اعلام نشده' : platforms}',
      'مجوزهای اعلام‌شده: ${manifest.permissions.isEmpty ? 'هیچ‌کدام' : manifest.permissions.join('، ')}',
      'سخت‌افزار ضروری: ${requiredHardware.isEmpty ? 'ندارد' : requiredHardware.join('، ')}',
      'سخت‌افزار اختیاری: ${optionalHardware.isEmpty ? 'ندارد' : optionalHardware.join('، ')}',
      'فرمان‌های افزونه:\n${commands.isEmpty ? 'ندارد' : commands}',
      'توجه: اعلام مجوز به معنی اعطای دسترسی نیست؛ دسترسی واقعی سخت‌افزار هنگام استفاده و با تأیید جداگانه درخواست می‌شود.',
    ].join('\n');
  }

  Future<void> _pickDevelopmentBundle() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      if (!file.name.toLowerCase().endsWith('.mdev')) {
        throw const FormatException('فقط بسته توسعه با پسوند .mdev پذیرفته می‌شود.');
      }
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('خواندن بسته توسعه ناموفق بود.');
      }
      if (!mounted) return;
      setState(() {
        _developmentBundleBytes = bytes;
        _developmentBundleName = file.name;
        _status = 'بسته توسعه انتخاب شد. اثر انگشت کلید ناشر را با منبع مستقل تطبیق بده و سپس نصب کن.';
      });
    } on MissingPluginException catch (error) {
      if (mounted) setState(() => _status = 'انتخابگر فایل اندروید فعال نیست. $error');
    } catch (error) {
      if (mounted) setState(() => _status = 'خواندن بسته توسعه ناموفق بود: $error');
    }
  }

  Future<void> _installDevelopmentBundle() async {
    final bytes = _developmentBundleBytes;
    final key = _publicKey.text.trim();
    if (_busy || bytes == null) return;
    if (key.isEmpty) {
      setState(() => _status = 'برای نصب بسته توسعه، کلید عمومی ناشر لازم است.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأیید نصب ماژول بومی'),
        content: const Text(
          'ماژول بومی کد اجرایی است و با سطح دسترسی خود برنامه مایکل اجرا می‌شود. '
          'فقط در صورتی نصب کن که ناشر و اثر انگشت کلید عمومی را از منبع مستقل تأیید کرده باشی. '
          'بسته نامعتبر یا ناسازگار پیش از فعال‌سازی رد می‌شود.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('تأیید و نصب'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _status = 'در حال بررسی امضا، checksum، سازگاری و نصب تراکنشی ماژول‌ها...';
    });
    try {
      final bundle = await _developmentInstaller.install(bytes, publicKey: key);
      if (!mounted) return;
      setState(() {
        _developmentBundleBytes = null;
        _developmentBundleName = null;
        _status = 'بسته توسعه ' + bundle.id + ' نسخه ' + bundle.version +
            ' با موفقیت فعال شد؛ ' + bundle.modules.length.toString() +
            ' ماژول بومی ثبت شد. نسخه‌های قبلی برای بازیابی نگهداری شدند.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'نصب بسته توسعه ناموفق بود و بازیابی نسخه قبلی تلاش شد: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPackage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      if (!file.name.toLowerCase().endsWith('.mplugin')) {
        throw const FormatException('فقط فایل افزونه با پسوند .mplugin پذیرفته می‌شود.');
      }
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('خواندن فایل انتخاب‌شده ناموفق بود.');
      }
      final manifest = widget.platform.inspectPackage(bytes);
      if (!mounted) return;
      setState(() {
        _packageBytes = bytes;
        _packageName = file.name;
        _status = 'افزونه: ${manifest.name} نسخه ${manifest.version}\n'
            'شناسه ناشر: ${manifest.publisherId}\n'
            'شناسه کلید: ${manifest.publisherKeyId}\n'
            'کلید عمومی ناشر را از منبع مستقل دریافت و اثر انگشت آن را تطبیق بده.';
      });
    } on MissingPluginException catch (error) {
      if (mounted) setState(() => _status = 'انتخابگر فایل اندروید فعال نیست؛ اعتبار فایل بررسی نشده است. $error');
    } catch (error) {
      if (mounted) setState(() => _status = 'خطا در خواندن یا بررسی افزونه: $error');
    }
  }

  Future<void> _pickPublicKeyFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final name = file.name.toLowerCase();
      if (!(name.endsWith('.hex') ||
          name.endsWith('.txt') ||
          name.endsWith('.key'))) {
        throw const FormatException('فایل کلید باید پسوند .hex، .txt یا .key داشته باشد.');
      }
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty || bytes.length > 4096) {
        throw const FormatException('فایل کلید خالی یا بیش از حد بزرگ است.');
      }
      final value = utf8.decode(bytes).trim();
      final fingerprint = _fingerprintFor(value);
      if (!mounted) return;
      setState(() {
        _publicKey.text = value;
        _keyFileName = file.name;
        _publisherFingerprint = fingerprint;
        _status = 'کلید عمومی از فایل ${file.name} خوانده شد. '
            'اثر انگشت را پیش از اعتماد با منبع مستقل تطبیق بده.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'بارگذاری کلید عمومی ناموفق بود: $error');
    }
  }

  Future<void> _install() async {
    final bytes = _packageBytes;
    if (bytes == null || _busy) return;

    final manifest = widget.platform.inspectPackage(bytes);
    final suppliedKey = _publicKey.text.trim();
    final alreadyTrusted = widget.platform.plugins.any((installed) =>
        installed.manifest.id == manifest.id &&
        installed.manifest.publisherId == manifest.publisherId &&
        installed.manifest.publisherKeyId == manifest.publisherKeyId);
    if (suppliedKey.isEmpty && !alreadyTrusted) {
      setState(() => _status = 'برای اولین نصب این ناشر، کلید عمومی لازم است.');
      return;
    }
    if (suppliedKey.isNotEmpty) {
      try {
        _decodePublicKey(suppliedKey);
      } catch (error) {
        setState(() => _status = 'کلید عمومی معتبر نیست: $error');
        return;
      }
    }

    setState(() {
      _busy = true;
      _status = 'در حال بررسی امضای ناشر و نصب/به‌روزرسانی افزونه...';
    });
    try {
      final plugin = await widget.platform.installPackage(
        bytes,
        publisherPublicKeyBase64: suppliedKey.isEmpty ? null : suppliedKey,
      );
      if (!mounted) return;
      setState(() {
        _packageBytes = null;
        _packageName = null;
        _packageReview = '';
        _keyFileName = null;
        _publicKey.clear();
        _publisherFingerprint = '';
        _status = 'افزونه ${plugin.manifest.name} نسخه ${plugin.manifest.version} نصب/به‌روزرسانی شد؛ وضعیت فعال‌سازی قبلی حفظ شد.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'نصب افزونه انجام نشد: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _publicKey.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('مدیریت افزونه‌های مایکل')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'افزودن یا به‌روزرسانی افزونه',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'فایل .mplugin شامل کد و فایل‌های افزونه است. '
                        'برای تأیید ناشر، کلید عمومی همان ناشر لازم است. '
                        'در اولین اعتماد، اثر انگشت SHA-256 را از یک منبع مستقل '
                        'تطبیق بده؛ کلید خصوصی را هرگز وارد یا منتشر نکن.',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'به‌روزرسانی امضاشده افزونه می‌تواند کارت‌های داشبورد، '
                        'فرمان‌های چت، تنظیمات و دانش تخصصی را در خود مایکل اضافه یا اصلاح کند؛ '
                        'بدون نیاز به انتشار APK تازه برای هر قابلیت. رابط افزونه‌ای از اجزای '
                        'محدود و امن میزبان ساخته می‌شود و اجازه اجرای کد بومی دلخواه ندارد.',
                        style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.45),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickPackage,
                        icon: const Icon(Icons.folder_open),
                        label: Text(_packageName ?? 'انتخاب فایل .mplugin'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickDevelopmentBundle,
                        icon: const Icon(Icons.extension),
                        label: Text(_developmentBundleName ?? 'انتخاب بسته توسعه بومی .mdev'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickPublicKeyFile,
                        icon: const Icon(Icons.key),
                        label: Text(_keyFileName ?? 'انتخاب فایل کلید عمومی .hex'),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _publicKey,
                        decoration: const InputDecoration(
                          labelText: 'کلید عمومی Ed25519 (Base64 یا Hex)',
                          hintText: 'Base64 یا ۶۴ رقم Hex',
                        ),
                        minLines: 1,
                        maxLines: 2,
                        onChanged: _updateFingerprint,
                      ),
                      if (_publisherFingerprint.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        const Text('اثر انگشت SHA-256 کلید ناشر:'),
                        SelectableText(
                          _publisherFingerprint,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ],
                      if (_packageReview.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Divider(),
                        SelectableText(
                          _packageReview,
                          style: const TextStyle(fontSize: 12, height: 1.55),
                        ),
                      ],
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _busy || _packageBytes == null ? null : _install,
                        icon: const Icon(Icons.verified_user),
                        label: const Text('بررسی امضا و نصب / به‌روزرسانی'),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _busy || _developmentBundleBytes == null ? null : _installDevelopmentBundle,
                        icon: const Icon(Icons.memory),
                        label: const Text('تأیید ناشر و نصب بسته توسعه'),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(_status, style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'افزونه‌های نصب‌شده (${widget.platform.plugins.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (widget.platform.plugins.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('هنوز افزونه‌ای نصب نشده است.'),
                  ),
                ),
              for (final plugin in widget.platform.plugins)
                Card(
                  child: ListTile(
                    title: Text(plugin.manifest.name),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${plugin.manifest.id}\nنسخه ${plugin.manifest.version} · '
                          '${plugin.enabled ? 'فعال' : 'غیرفعال'}',
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: [
                            if (plugin.manifest.homeContributions.isNotEmpty)
                              Chip(
                                avatar: const Icon(Icons.dashboard_customize, size: 14),
                                label: Text('${plugin.manifest.homeContributions.length} کارت'),
                                visualDensity: VisualDensity.compact,
                              ),
                            if (plugin.manifest.commands.isNotEmpty)
                              Chip(
                                avatar: const Icon(Icons.bolt, size: 14),
                                label: Text('${plugin.manifest.commands.length} فرمان'),
                                visualDensity: VisualDensity.compact,
                              ),
                            if (plugin.manifest.settingsContributions.isNotEmpty)
                              Chip(
                                avatar: const Icon(Icons.tune, size: 14),
                                label: Text('${plugin.manifest.settingsContributions.length} تنظیم'),
                                visualDensity: VisualDensity.compact,
                              ),
                            if (plugin.manifest.contextContributions.isNotEmpty)
                              Chip(
                                avatar: const Icon(Icons.psychology_alt_outlined, size: 14),
                                label: Text('${plugin.manifest.contextContributions.length} دانش تخصصی'),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                      ],
                    ),
                    isThreeLine: true,
                    leading: const Icon(Icons.extension),
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) async {
                        try {
                          if (value == 'toggle') {
                            await widget.platform.setEnabled(
                              plugin.manifest.id,
                              !plugin.enabled,
                            );
                          } else if (value == 'remove') {
                            await widget.platform.uninstall(plugin.manifest.id);
                          }
                          if (mounted) setState(() {});
                        } catch (error) {
                          if (mounted) {
                            setState(() => _status = 'عملیات افزونه ناموفق بود: $error');
                          }
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'toggle',
                          child: Text(plugin.enabled ? 'غیرفعال‌کردن' : 'فعال‌کردن'),
                        ),
                        const PopupMenuItem(
                          value: 'remove',
                          child: Text('حذف افزونه'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
}
