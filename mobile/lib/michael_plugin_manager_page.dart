import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'plugins/michael_plugin_platform.dart';

class MichaelPluginManagerPage extends StatefulWidget {
  const MichaelPluginManagerPage({super.key, required this.platform});

  final MichaelPluginPlatform platform;

  @override
  State<MichaelPluginManagerPage> createState() => _MichaelPluginManagerPageState();
}

class _MichaelPluginManagerPageState extends State<MichaelPluginManagerPage> {
  final TextEditingController _publicKey = TextEditingController();
  Uint8List? _packageBytes;
  String? _packageName;
  String? _keyFileName;
  String _status = 'بسته افزونه با پسوند .mplugin را انتخاب کن.';
  bool _busy = false;
  String _publisherFingerprint = '';

  void _updateFingerprint(String value) {
    try {
      final normalized = value.trim().replaceAll(RegExp(r'\s+'), '');
      final bytes = RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(normalized)
          ? Uint8List.fromList(List.generate(
              32,
              (i) => int.parse(normalized.substring(i * 2, i * 2 + 2), radix: 16),
            ))
          : base64.decode(normalized);
      if (bytes.length != 32) throw const FormatException('invalid key length');
      setState(() => _publisherFingerprint = sha256.convert(bytes).toString().toUpperCase());
    } catch (_) {
      setState(() => _publisherFingerprint = '');
    }
  }

  Future<void> _pickPackage() async {
    try {
      // Android's native picker may reject custom extensions such as .mplugin.
      // Pick any file, then enforce the package extension ourselves before
      // reading or inspecting its contents. Package signature/manifest checks
      // remain mandatory in inspectPackage() and installPackage().
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      if (!file.name.toLowerCase().endsWith('.mplugin')) {
        throw Exception('فقط فایل افزونه با پسوند .mplugin پذیرفته می‌شود.');
      }
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw Exception('خواندن فایل انتخاب‌شده ناموفق بود.');
      }
      final manifest = widget.platform.inspectPackage(bytes);
      if (!mounted) return;
      setState(() {
        _packageBytes = bytes;
        _packageName = file.name;
        _status = 'ناشر: ${manifest.publisherId}\nشناسه کلید: ${manifest.publisherKeyId}\nافزونه: ${manifest.name} نسخه ${manifest.version}\nاثر انگشت کلید را از منبع مستقل ناشر تطبیق بده.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'فایل افزونه معتبر نیست: $error');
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
      if (!(name.endsWith('.hex') || name.endsWith('.txt') || name.endsWith('.key'))) {
        throw Exception('فایل کلید باید با پسوند .hex، .txt یا .key باشد.');
      }
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty || bytes.length > 4096) {
        throw Exception('فایل کلید خالی یا بیش از حد بزرگ است.');
      }
      final value = utf8.decode(bytes).trim();
      final normalized = value.replaceAll(RegExp(r'\\s+'), '');
      final keyBytes = RegExp(r'^[a-fA-F0-9]{64}
    final bytes = _packageBytes;
    if (bytes == null || _busy) return;
    if (_publicKey.text.trim().isEmpty) {
      setState(() => _status = 'برای بررسی امضای ناشر، کلید عمومی Ed25519 لازم است.');
      return;
    }
    setState(() {
      _busy = true;
      _status = 'در حال بررسی امضا و نصب افزونه...';
    });
    try {
      final plugin = await widget.platform.installPackage(
        bytes,
        publisherPublicKeyBase64: _publicKey.text,
      );
      if (!mounted) return;
      setState(() {
        _packageBytes = null;
        _packageName = null;
        _publicKey.clear();
        _keyFileName = null;
        _publisherFingerprint = '';
        _status = 'افزونه ${plugin.manifest.name} نصب و فعال شد.';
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
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('افزودن یا به‌روزرسانی افزونه', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 8),
                const Text('برای نصب یا به‌روزرسانی، ابتدا بسته امضاشده .mplugin و سپس فایل کلید عمومی همان انتشار (.hex) را وارد کن. کد منبع خام به‌تنهایی بسته قابل نصب نیست. در اولین نصب، اثر انگشت SHA-256 کلید را از منبع مستقل ناشر تطبیق بده؛ کلید خصوصی را هرگز وارد نکن.'),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickPackage,
                  icon: const Icon(Icons.folder_open),
                  label: Text(_packageName ?? 'انتخاب فایل .mplugin'),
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
                    labelText: 'کلید عمومی Ed25519 ناشر (Base64 یا Hex)',
                    hintText: 'Base64 یا ۶۴ رقم Hex',
                  ),
                  minLines: 1,
                  maxLines: 2,
                  onChanged: _updateFingerprint,
                ),
                if (_publisherFingerprint.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('اثر انگشت SHA-256 کلید ناشر:'),
                  SelectableText(_publisherFingerprint, style: const TextStyle(fontSize: 11)),
                ],
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _busy || _packageBytes == null ? null : _install,
                  icon: const Icon(Icons.verified_user),
                  label: const Text('بررسی امضا و نصب / به‌روزرسانی'),
                ),
                const SizedBox(height: 8),
                SelectableText(_status, style: const TextStyle(fontSize: 12)),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Text('افزونه‌های نصب‌شده (${widget.platform.plugins.length})',
            style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (widget.platform.plugins.isEmpty)
            const Card(child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('هنوز افزونه‌ای نصب نشده است.'),
            )),
          for (final plugin in widget.platform.plugins)
            Card(
              child: ListTile(
                title: Text(plugin.manifest.name),
                subtitle: Text('${plugin.manifest.id}\nنسخه ${plugin.manifest.version} · ${plugin.enabled ? 'فعال' : 'غیرفعال'}'),
                isThreeLine: true,
                leading: const Icon(Icons.extension),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) async {
                    try {
                      if (value == 'toggle') {
                        await widget.platform.setEnabled(plugin.manifest.id, !plugin.enabled);
                      } else if (value == 'remove') {
                        await widget.platform.uninstall(plugin.manifest.id);
                      }
                      if (mounted) setState(() {});
                    } catch (error) {
                      if (mounted) setState(() => _status = 'عملیات افزونه ناموفق بود: $error');
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'toggle', child: Text(plugin.enabled ? 'غیرفعال‌کردن' : 'فعال‌کردن')),
                    const PopupMenuItem(value: 'remove', child: Text('حذف افزونه')),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
).hasMatch(normalized)
          ? Uint8List.fromList(List.generate(32, (i) =>
              int.parse(normalized.substring(i * 2, i * 2 + 2), radix: 16)))
          : base64.decode(normalized);
      if (keyBytes.length != 32) {
        throw const FormatException('کلید عمومی Ed25519 باید ۳۲ بایت باشد.');
      }
      if (!mounted) return;
      setState(() {
        _publicKey.text = normalized;
        _keyFileName = file.name;
        _updateFingerprint(normalized);
        _status = 'کلید عمومی از فایل ${file.name} بارگذاری شد. اثر انگشت را با منبع مستقل تطبیق بده.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'بارگذاری کلید عمومی ناموفق بود: $error');
    }
  }

  Future<void> _install() async {
    final bytes = _packageBytes;
    if (bytes == null || _busy) return;
    if (_publicKey.text.trim().isEmpty) {
      setState(() => _status = 'برای بررسی امضای ناشر، کلید عمومی Ed25519 لازم است.');
      return;
    }
    setState(() {
      _busy = true;
      _status = 'در حال بررسی امضا و نصب افزونه...';
    });
    try {
      final plugin = await widget.platform.installPackage(
        bytes,
        publisherPublicKeyBase64: _publicKey.text,
      );
      if (!mounted) return;
      setState(() {
        _packageBytes = null;
        _packageName = null;
        _publicKey.clear();
        _publisherFingerprint = '';
        _status = 'افزونه ${plugin.manifest.name} نصب و فعال شد.';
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
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('نصب افزونه جدید', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 8),
                const Text('در اولین نصب، کلید واردشده به‌صورت TOFU ثبت می‌شود. اثر انگشت SHA-256 را از کانال مستقل و رسمی ناشر تطبیق بده؛ کلید خصوصی هرگز نباید منتشر شود.'),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickPackage,
                  icon: const Icon(Icons.folder_open),
                  label: Text(_packageName ?? 'انتخاب فایل .mplugin'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _publicKey,
                  decoration: const InputDecoration(
                    labelText: 'کلید عمومی Ed25519 ناشر (Base64 یا Hex)',
                    hintText: 'Base64 یا ۶۴ رقم Hex',
                  ),
                  minLines: 1,
                  maxLines: 2,
                  onChanged: _updateFingerprint,
                ),
                if (_publisherFingerprint.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('اثر انگشت SHA-256 کلید ناشر:'),
                  SelectableText(_publisherFingerprint, style: const TextStyle(fontSize: 11)),
                ],
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _busy || _packageBytes == null ? null : _install,
                  icon: const Icon(Icons.verified_user),
                  label: const Text('تأیید امضا و نصب'),
                ),
                const SizedBox(height: 8),
                SelectableText(_status, style: const TextStyle(fontSize: 12)),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Text('افزونه‌های نصب‌شده (${widget.platform.plugins.length})',
            style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (widget.platform.plugins.isEmpty)
            const Card(child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('هنوز افزونه‌ای نصب نشده است.'),
            )),
          for (final plugin in widget.platform.plugins)
            Card(
              child: ListTile(
                title: Text(plugin.manifest.name),
                subtitle: Text('${plugin.manifest.id}\nنسخه ${plugin.manifest.version} · ${plugin.enabled ? 'فعال' : 'غیرفعال'}'),
                isThreeLine: true,
                leading: const Icon(Icons.extension),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) async {
                    try {
                      if (value == 'toggle') {
                        await widget.platform.setEnabled(plugin.manifest.id, !plugin.enabled);
                      } else if (value == 'remove') {
                        await widget.platform.uninstall(plugin.manifest.id);
                      }
                      if (mounted) setState(() {});
                    } catch (error) {
                      if (mounted) setState(() => _status = 'عملیات افزونه ناموفق بود: $error');
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'toggle', child: Text(plugin.enabled ? 'غیرفعال‌کردن' : 'فعال‌کردن')),
                    const PopupMenuItem(value: 'remove', child: Text('حذف افزونه')),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
