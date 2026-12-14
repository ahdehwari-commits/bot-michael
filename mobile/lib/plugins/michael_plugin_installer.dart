import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'michael_plugin_manifest.dart';

typedef MichaelPluginSignatureVerifier = Future<bool> Function({
  required Uint8List signedPayload,
  required Uint8List signature,
});

class MichaelInstalledPlugin {
  const MichaelInstalledPlugin({
    required this.manifest,
    required this.directory,
  });

  final MichaelPluginManifest manifest;
  final Directory directory;
}

/// Installs signed .mplugin ZIP packages into app-private storage.
///
/// A signature verifier is mandatory: checksum validation alone detects
/// corruption but does not establish publisher authenticity.
class MichaelPluginInstaller {
  MichaelPluginInstaller({
    required this.rootDirectory,
    this.maxPackageBytes = 32 * 1024 * 1024,
    this.maxExpandedBytes = 64 * 1024 * 1024,
    this.maxFiles = 256,
  });

  final Directory rootDirectory;
  final int maxPackageBytes;
  final int maxExpandedBytes;
  final int maxFiles;
  static const int _maxSingleFileBytes = 16 * 1024 * 1024;

  Future<MichaelInstalledPlugin> install(
    Uint8List packageBytes, {
    required MichaelPluginSignatureVerifier verifySignature,
  }) async {
    if (packageBytes.isEmpty || packageBytes.length > maxPackageBytes) {
      throw const FormatException('Plugin package size is outside allowed limits.');
    }

    final archive = ZipDecoder().decodeBytes(packageBytes, verify: true);
    if (archive.files.length > maxFiles) {
      throw const FormatException('Plugin package contains too many files.');
    }

    final files = <String, Uint8List>{};
    var expandedBytes = 0;
    for (final entry in archive.files) {
      final name = _safeArchivePath(entry.name);
      if (entry.isSymbolicLink) {
        throw FormatException('Plugin packages cannot contain symbolic links: $name');
      }
      if (!entry.isFile) continue;
      if (entry.size > _maxSingleFileBytes) {
        throw FormatException('Plugin file exceeds the per-file size limit: $name');
      }
      if (files.containsKey(name)) {
        throw FormatException('Duplicate plugin package path: $name');
      }
      expandedBytes += entry.size;
      if (expandedBytes > maxExpandedBytes) {
        throw const FormatException('Expanded plugin package exceeds allowed size.');
      }
      final content = Uint8List.fromList(entry.content);
      files[name] = content;
    }

    final manifestBytes = files['manifest.json'];
    final checksumsBytes = files['checksums.json'];
    final signature = files['signature.ed25519'];
    if (manifestBytes == null || checksumsBytes == null || signature == null) {
      throw const FormatException('Plugin package is missing manifest, checksums or signature.');
    }

    final manifest = MichaelPluginManifest.decode(utf8.decode(manifestBytes));
    if (!files.containsKey(manifest.entrypoint)) {
      throw FormatException('Plugin entrypoint not found: ${manifest.entrypoint}');
    }

    final decodedChecksums = jsonDecode(utf8.decode(checksumsBytes));
    if (decodedChecksums is! Map<String, dynamic>) {
      throw const FormatException('Plugin checksums must be a JSON object.');
    }
    final expectedPaths = files.keys
        .where((path) => path != 'checksums.json' && path != 'signature.ed25519')
        .toSet();
    if (decodedChecksums.keys.toSet().difference(expectedPaths).isNotEmpty ||
        expectedPaths.difference(decodedChecksums.keys.toSet()).isNotEmpty) {
      throw const FormatException('Plugin checksums do not cover the exact package contents.');
    }

    for (final path in expectedPaths) {
      final expected = decodedChecksums[path];
      if (expected is! String ||
          !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(expected)) {
        throw FormatException('Invalid SHA-256 checksum for $path.');
      }
      final actual = sha256.convert(files[path]!).toString();
      if (actual.toLowerCase() != expected.toLowerCase()) {
        throw FormatException('Plugin file checksum mismatch: $path');
      }
    }

    final signedPayload = Uint8List.fromList([
      ...manifestBytes,
      10,
      ...checksumsBytes,
    ]);
    if (!await verifySignature(
      signedPayload: signedPayload,
      signature: signature,
    )) {
      throw const FormatException('Plugin publisher signature is invalid or untrusted.');
    }

    final pluginRoot = Directory('${rootDirectory.path}/plugins');
    final stagingRoot = Directory(
      '${pluginRoot.path}/.staging-${manifest.id}-${DateTime.now().microsecondsSinceEpoch}',
    );
    final destination = Directory(
      '${pluginRoot.path}/${manifest.id}/${manifest.version}',
    );

    if (await destination.exists()) {
      throw StateError('This plugin version is already installed.');
    }

    await stagingRoot.create(recursive: true);
    try {
      for (final entry in files.entries) {
        final output = File('${stagingRoot.path}/${entry.key}');
        await output.parent.create(recursive: true);
        await output.writeAsBytes(entry.value, flush: true);
      }
      await destination.parent.create(recursive: true);
      await stagingRoot.rename(destination.path);
    } catch (_) {
      if (await stagingRoot.exists()) {
        await stagingRoot.delete(recursive: true);
      }
      rethrow;
    }

    return MichaelInstalledPlugin(manifest: manifest, directory: destination);
  }

  Future<void> uninstall(String pluginId, String version) async {
    if (!RegExp(r'^[a-zA-Z0-9]+(\.[a-zA-Z0-9_-]+){2,}$').hasMatch(pluginId) ||
        !RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$').hasMatch(version)) {
      throw const FormatException('Invalid plugin identity.');
    }
    final target = Directory(
      '${rootDirectory.path}/plugins/$pluginId/$version',
    );
    if (await target.exists()) {
      await target.delete(recursive: true);
    }
  }

  String _safeArchivePath(String input) {
    final normalized = input.replaceAll('\\', '/').replaceFirst(RegExp(r'/+
    if (normalized.isEmpty ||
        normalized.startsWith('/') ||
        normalized.contains(':') ||
        normalized.split('/').any((part) => part == '..' || part.isEmpty)) {
      throw FormatException('Unsafe plugin archive path: $input');
    }
    return normalized;
  }
}
), '');
    if (normalized.isEmpty ||
        normalized.startsWith('/') ||
        normalized.contains(':') ||
        normalized.split('/').any((part) => part == '..' || part.isEmpty)) {
      throw FormatException('Unsafe plugin archive path: $input');
    }
    return normalized;
  }
}
