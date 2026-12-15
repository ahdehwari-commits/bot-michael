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

  Uint8List _decodePublicKey(String value) {
    final normalized = value.trim().replaceAll(RegExp(r'\\s+'), '');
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
      final embeddedKey = widget.platform.inspectPackagePublisherPublicKey(bytes);
      if (!mounted) return;
      setState(() {
        _packageBytes = bytes;
        _packageName = file.name;
        if (embeddedKey != null) {
          _publicKey.text = embeddedKey;
          _keyFileName = 'کلید تعبیه‌شده در بسته';
          _publisherFingerprint = _fingerprintFor(embeddedKey);
        } else {
          _publicKey.clear();
          _keyFileName = null;
          _publisherFingerprint = '';
        }
        _status = 'افزونه: \${manifest.name} نسخه \${manifest.version}\n'
            'شناسه ناشر: \${manifest.publisherId}\n'
            'شناسه کلید: \${manifest.publisherKeyId}\n' +
            (embeddedKey == null
                ? 'این بسته کلید عمومی تعبیه‌شده ندارد؛ کلید ناشر را جداگانه وارد کن.'
                : 'کلید عمومی از داخل خود بسته خوانده شد. اثر انگشت بالا را پیش از اولین اعتماد با اثر انگشت منبع رسمی تطبیق بده؛ کلید داخل بسته به‌تنهایی هویت ناشر را اثبات نمی‌کند.');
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

    try {
      _decodePublicKey(_publicKey.text);
    } catch (error) {
      setState(() => _status = 'کلید عمومی معتبر نیست: $error');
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
        _keyFileName = null;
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

  Future<void> _openPluginCommands(MichaelManagedPlugin plugin) async {
    if (!plugin.enabled) {
      setState(() => _status = 'ابتدا افزونه را فعال کن.');
      return;
    }
    var busyCommand = false;
    String resultText = 'برای اجرای هر فرمان، دکمه مربوط را بزن.';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(plugin.manifest.name),
            content: SizedBox(
              width: double.maxFinite,
              child: plugin.manifest.commands.isEmpty
                  ? const Text('این افزونه در Manifest فرمان قابل اجرا ثبت نکرده است.')
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 280,
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final command in plugin.manifest.commands)
                                Card(
                                  child: ListTile(
                                    title: Text(command.phrases.first),
                                    subtitle: Text(command.id),
                                    trailing: const Icon(Icons.play_arrow),
                                    enabled: !busyCommand,
                                    onTap: () async {
                                      updateDialog(() {
                                        busyCommand = true;
                                        resultText = 'در حال اجرای فرمان ${command.id}...';
                                      });
                                      final output = await widget.platform.executeCommand(
                                        pluginId: plugin.manifest.id,
                                        commandId: command.id,
                                      );
                                      if (!dialogContext.mounted) return;
                                      updateDialog(() {
                                        busyCommand = false;
                                        resultText = output;
                                      });
                                      if (mounted) setState(() => _status = output);
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            resultText,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: busyCommand ? null : () => Navigator.of(dialogContext).pop(),
                child: const Text('بستن'),
              ),
            ],
          ),
        ),
      ),
    );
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
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _busy || _packageBytes == null ? null : _install,
                        icon: const Icon(Icons.verified_user),
                        label: const Text('بررسی امضا و نصب / به‌روزرسانی'),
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
                    subtitle: Text(
                      '${plugin.manifest.id}\nنسخه ${plugin.manifest.version} · '
                      '${plugin.enabled ? 'فعال' : 'غیرفعال'}',
                    ),
                    isThreeLine: true,
                    leading: const Icon(Icons.extension),
                    onTap: () => _openPluginCommands(plugin),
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
