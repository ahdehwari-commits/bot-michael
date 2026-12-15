import 'dart:typed_data';

/// Reads ZIP central-directory metadata before any entry is inflated.
/// ZIP64 and encrypted entries are rejected intentionally until bounded
/// ZIP64 parsing is implemented and independently tested.
void validateMichaelPluginZip(
  Uint8List bytes, {
  required int maxFiles,
  required int maxSingleFileBytes,
  required int maxExpandedBytes,
}) {
  if (bytes.length < 22) {
    throw const FormatException('Plugin ZIP is truncated.');
  }
  final view = ByteData.sublistView(bytes);
  final searchStart = bytes.length > 65557 ? bytes.length - 65557 : 0;
  var eocd = -1;
  for (var i = bytes.length - 22; i >= searchStart; i--) {
    if (view.getUint32(i, Endian.little) == 0x06054b50) {
      final commentLength = view.getUint16(i + 20, Endian.little);
      if (i + 22 + commentLength == bytes.length) {
        eocd = i;
        break;
      }
    }
  }
  if (eocd < 0) throw const FormatException('Plugin ZIP directory is missing.');
  final disk = view.getUint16(eocd + 4, Endian.little);
  final centralDisk = view.getUint16(eocd + 6, Endian.little);
  final diskEntries = view.getUint16(eocd + 8, Endian.little);
  final totalEntries = view.getUint16(eocd + 10, Endian.little);
  final centralSize = view.getUint32(eocd + 12, Endian.little);
  final centralOffset = view.getUint32(eocd + 16, Endian.little);
  if (disk != 0 || centralDisk != 0 || diskEntries != totalEntries ||
      totalEntries == 0xffff || centralSize == 0xffffffff ||
      centralOffset == 0xffffffff) {
    throw const FormatException('Multi-disk and ZIP64 plugin archives are not supported.');
  }
  if (totalEntries > maxFiles ||
      centralOffset + centralSize > eocd ||
      centralOffset + centralSize > bytes.length) {
    throw const FormatException('Plugin ZIP directory exceeds allowed bounds.');
  }

  var cursor = centralOffset;
  var expandedTotal = 0;
  for (var index = 0; index < totalEntries; index++) {
    if (cursor + 46 > centralOffset + centralSize ||
        view.getUint32(cursor, Endian.little) != 0x02014b50) {
      throw const FormatException('Plugin ZIP central directory is malformed.');
    }
    final flags = view.getUint16(cursor + 8, Endian.little);
    final compressedSize = view.getUint32(cursor + 20, Endian.little);
    final expandedSize = view.getUint32(cursor + 24, Endian.little);
    final nameLength = view.getUint16(cursor + 28, Endian.little);
    final extraLength = view.getUint16(cursor + 30, Endian.little);
    final commentLength = view.getUint16(cursor + 32, Endian.little);
    final recordLength = 46 + nameLength + extraLength + commentLength;
    if (cursor + recordLength > centralOffset + centralSize ||
        (flags & 0x0001) != 0 ||
        compressedSize == 0xffffffff ||
        expandedSize == 0xffffffff) {
      throw const FormatException('Encrypted, ZIP64, or malformed plugin entry rejected.');
    }
    if (expandedSize > maxSingleFileBytes) {
      throw const FormatException('Plugin entry exceeds the per-file expansion limit.');
    }
    expandedTotal += expandedSize;
    if (expandedTotal > maxExpandedBytes) {
      throw const FormatException('Plugin archive exceeds the total expansion limit.');
    }
    cursor += recordLength;
  }
  if (cursor != centralOffset + centralSize) {
    throw const FormatException('Plugin ZIP directory size does not match its entries.');
  }
}
