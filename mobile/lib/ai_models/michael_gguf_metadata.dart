import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Minimal bounded GGUF metadata reader. It reads metadata only, not tensors.
class MichaelGgufMetadata {
  const MichaelGgufMetadata({this.architecture, this.name, this.version});
  final String? architecture;
  final String? name;
  final int? version;

  static Future<MichaelGgufMetadata> read(File file) async {
    final raf = await file.open();
    try {
      final magic = await _read(raf, 4);
      if (ascii.decode(magic) != 'GGUF') {
        throw const FormatException('Invalid GGUF magic.');
      }
      final version = (await _u32(raf));
      if (version < 1 || version > 3) {
        throw FormatException('Unsupported GGUF version: $version');
      }
      await _u64(raf); // tensor count
      final kvCount = await _u64(raf);
      if (kvCount > 20000) throw const FormatException('GGUF metadata count too large.');
      String? architecture;
      String? name;
      for (var i = 0; i < kvCount; i++) {
        if (raf.positionSync() > 16 * 1024 * 1024) {
          throw const FormatException('GGUF metadata section exceeds safe read limit.');
        }
        final key = await _string(raf);
        final type = await _u32(raf);
        if (key == 'general.architecture' && type == 8) {
          architecture = await _string(raf);
        } else if (key == 'general.name' && type == 8) {
          name = await _string(raf);
        } else {
          await _skipValue(raf, type, 0);
        }
        if (raf.positionSync() > 16 * 1024 * 1024) {
          throw const FormatException('GGUF metadata section exceeds safe read limit.');
        }
      }
      return MichaelGgufMetadata(
        architecture: architecture,
        name: name,
        version: version,
      );
    } finally {
      await raf.close();
    }
  }

  static Future<Uint8List> _read(RandomAccessFile raf, int length) async {
    final data = await raf.read(length);
    if (data.length != length) throw const FormatException('Truncated GGUF metadata.');
    return data;
  }

  static Future<int> _u32(RandomAccessFile raf) async {
    final b = await _read(raf, 4);
    return ByteData.sublistView(b).getUint32(0, Endian.little);
  }

  static Future<int> _u64(RandomAccessFile raf) async {
    final b = await _read(raf, 8);
    return ByteData.sublistView(b).getUint64(0, Endian.little);
  }

  static Future<String> _string(RandomAccessFile raf) async {
    final length = await _u64(raf);
    if (length > 1024 * 1024) throw const FormatException('GGUF metadata string too large.');
    return utf8.decode(await _read(raf, length), allowMalformed: false);
  }

  static Future<void> _skipValue(RandomAccessFile raf, int type, int depth) async {
    if (depth > 4) throw const FormatException('GGUF metadata array nesting too deep.');
    const sizes = <int, int>{
      0:1, 1:1, 2:2, 3:2, 4:4, 5:4, 6:4, 7:1, 10:8, 11:8, 12:8
    };
    final size = sizes[type];
    if (size != null) {
      await _read(raf, size);
      return;
    }
    if (type == 8) {
      await _string(raf);
      return;
    }
    if (type == 9) {
      final elementType = await _u32(raf);
      final count = await _u64(raf);
      if (count > 100000) throw const FormatException('GGUF metadata array too large.');
      for (var i = 0; i < count; i++) {
        await _skipValue(raf, elementType, depth + 1);
      }
      return;
    }
    throw FormatException('Unknown GGUF metadata value type: $type');
  }
}
