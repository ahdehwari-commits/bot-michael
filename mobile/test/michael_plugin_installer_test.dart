import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_installer.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('michael-plugin-test-');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  Uint8List buildPackage({String script = 'globalThis.plugin = true;'}) {
    const manifest = '''
    {
      "schemaVersion": 1,
      "id": "com.michael.skills.sample",
      "name": "افزونه نمونه",
      "version": "1.0.0",
      "publisher": {"id": "org.michael.test", "keyId": "test-key-1"},
      "host": {"minVersion": "0.3.0", "minBuild": 3},
      "platforms": {"android": {"support": "full"}, "web": {"support": "partial"}, "ios": {"support": "full"}},
      "api": {"min": "1.0.0", "max": "1.x"},
      "entrypoint": "runtime/main.js",
      "permissions": [],
      "contributions": {}
    }
    ''';
    final manifestBytes = utf8.encode(manifest);
    final scriptBytes = utf8.encode(script);
    final checksums = jsonEncode({
      'manifest.json': sha256.convert(manifestBytes).toString(),
      'runtime/main.js': sha256.convert(scriptBytes).toString(),
    });
    final archive = Archive()
      ..addFile(ArchiveFile.string('manifest.json', manifest))
      ..addFile(ArchiveFile.string('runtime/main.js', script))
      ..addFile(ArchiveFile.string('checksums.json', checksums))
      ..addFile(ArchiveFile.bytes('signature.ed25519', [1, 2, 3]));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  test('installs only after checksums and publisher signature pass', () async {
    final installer = MichaelPluginInstaller(rootDirectory: root);
    final installed = await installer.install(
      buildPackage(),
      verifySignature: ({required signedPayload, required signature}) async =>
          signature.length == 3 && signedPayload.isNotEmpty,
    );

    expect(installed.manifest.id, 'com.michael.skills.sample');
    expect(await File('${installed.directory.path}/runtime/main.js').exists(), isTrue);
  });

  test('rejects invalid publisher signature without writing a package', () async {
    final installer = MichaelPluginInstaller(rootDirectory: root);
    await expectLater(
      installer.install(
        buildPackage(),
        verifySignature: ({required signedPayload, required signature}) async => false,
      ),
      throwsFormatException,
    );
    expect(await Directory('${root.path}/plugins').exists(), isFalse);
  });

  test('rejects a tampered plugin script', () async {
    final package = buildPackage();
    // Alter one byte in the archive; ZIP integrity verification must reject it.
    package[package.length - 8] ^= 0x01;
    final installer = MichaelPluginInstaller(rootDirectory: root);
    await expectLater(
      installer.install(
        package,
        verifySignature: ({required signedPayload, required signature}) async => true,
      ),
      throwsA(anything),
    );
  });

  test('uninstall removes only the selected version directory', () async {
    final installer = MichaelPluginInstaller(rootDirectory: root);
    final installed = await installer.install(
      buildPackage(),
      verifySignature: ({required signedPayload, required signature}) async => true,
    );
    await installer.uninstall(installed.manifest.id, installed.manifest.version);
    expect(await installed.directory.exists(), isFalse);
  });
}
