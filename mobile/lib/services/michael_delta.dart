import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// MDEL1: magic, then C (uint64 offset, uint32 length), or
/// A (uint32 length, literal bytes); E terminates. Integers big endian.
/// Output is temporary; caller must still verify Android package/signature.
class MichaelDelta {
  static Future<File> apply(File base, File patch, File output, {
    required String baseSha256,
    required String targetSha256,
    required int targetSize,
  }) async {
    if (targetSize <= 0 || targetSize > 512 * 1024 * 1024 ||
        await output.exists()) {
      throw const FormatException('Invalid delta destination or size');
    }
    final actual = (await sha256.bind(base.openRead()).first).toString();
    if (actual != baseSha256.toLowerCase()) {
      throw const FormatException('Delta base mismatch');
    }
    final p = await patch.open();
    RandomAccessFile? b;
    RandomAccessFile? o;
    try {
      b = await base.open();
      o = await output.open(mode: FileMode.writeOnly);
      Future<Uint8List> read(int n) async {
        final bytes = await p.read(n);
        if (bytes.length != n) throw const FormatException('Truncated delta');
        return bytes;
      }
      int u32(Uint8List v) => ByteData.sublistView(v).getUint32(0);
      if (String.fromCharCodes(await read(5)) != 'MDEL1') {
        throw const FormatException('Invalid delta header');
      }
      var written = 0;
      final baseLength = await b.length();
      while (true) {
        final op = (await read(1))[0];
        if (op == 69) break;
        var offset = 0;
        late int length;
        if (op == 67) {
          final h = ByteData.sublistView(await read(12));
          offset = h.getUint64(0);
          length = h.getUint32(8);
          if (offset > baseLength || length > baseLength - offset) {
            throw const FormatException('Invalid delta copy');
          }
          await b.setPosition(offset);
        } else if (op == 65) {
          length = u32(await read(4));
        } else {
          throw const FormatException('Invalid delta operation');
        }
        if (length == 0 || length > targetSize - written) {
          throw const FormatException('Invalid delta length');
        }
        var remaining = length;
        while (remaining > 0) {
          final n = remaining > 65536 ? 65536 : remaining;
          final bytes = op == 67 ? await b.read(n) : await read(n);
          if (bytes.length != n) throw const FormatException('Truncated base');
          await o.writeFrom(bytes);
          remaining -= n;
        }
        written += length;
      }
      if (written != targetSize || await p.position() != await p.length()) {
        throw const FormatException('Invalid delta output size');
      }
      await o.close();
      o = null;
      final digest = (await sha256.bind(output.openRead()).first).toString();
      if (digest != targetSha256.toLowerCase()) {
        throw const FormatException('Delta output hash mismatch');
      }
      return output;
    } catch (_) {
      if (o != null) { await o.close(); o = null; }
      if (await output.exists()) await output.delete();
      rethrow;
    } finally {
      if (o != null) await o.close();
      if (b != null) await b.close();
      await p.close();
    }
  }
}
