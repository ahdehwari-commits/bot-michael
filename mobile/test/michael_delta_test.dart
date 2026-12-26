import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/services/michael_delta.dart';

void main() {
  test('reconstructs copy and literal operations and verifies SHA-256', () async {
    final directory = await Directory.systemTemp.createTemp('michael-delta-');
    addTearDown(() => directory.delete(recursive: true));
    final baseBytes = 'abcdefghij'.codeUnits;
    final targetBytes = 'abcdXYZghij'.codeUnits;
    final base = File('${directory.path}/base.apk');
    final patch = File('${directory.path}/update.mdel');
    final output = File('${directory.path}/target.apk');
    await base.writeAsBytes(baseBytes);

    final bytes = BytesBuilder();
    bytes.add('MDEL1'.codeUnits);
    bytes.add([67]);
    final copyHeader = ByteData(12)
      ..setUint64(0, 0)
      ..setUint32(8, 4);
    bytes.add(copyHeader.buffer.asUint8List());
    bytes.add([65]);
    final literalHeader = ByteData(4)..setUint32(0, 3);
    bytes.add(literalHeader.buffer.asUint8List());
    bytes.add('XYZ'.codeUnits);
    bytes.add([67]);
    final secondCopy = ByteData(12)
      ..setUint64(0, 6)
      ..setUint32(8, 4);
    bytes.add(secondCopy.buffer.asUint8List());
    bytes.add([69]);
    await patch.writeAsBytes(bytes.takeBytes());

    final result = await MichaelDelta.apply(
      base, patch, output,
      baseSha256: sha256.convert(baseBytes).toString(),
      targetSha256: sha256.convert(targetBytes).toString(),
      targetSize: targetBytes.length,
    );
    expect(await result.readAsBytes(), targetBytes);
  });

  test('rejects a wrong base digest without leaving a partial APK', () async {
    final directory = await Directory.systemTemp.createTemp('michael-delta-bad-');
    addTearDown(() => directory.delete(recursive: true));
    final base = File('${directory.path}/base.apk')..writeAsStringSync('base');
    final patch = File('${directory.path}/update.mdel')..writeAsBytesSync('MDEL1E'.codeUnits);
    final output = File('${directory.path}/target.apk');
    await expectLater(
      MichaelDelta.apply(base, patch, output,
        baseSha256: List.filled(64, '0').join(),
        targetSha256: List.filled(64, '0').join(),
        targetSize: 1),
      throwsFormatException,
    );
    expect(await output.exists(), isFalse);
  });
}
