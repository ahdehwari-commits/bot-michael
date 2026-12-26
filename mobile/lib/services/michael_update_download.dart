import 'dart:io';
import 'package:crypto/crypto.dart';
import 'michael_update_metadata.dart';

/// HTTPS downloader with redirect validation, byte limits and SHA-256 checks.
class MichaelUpdateDownload {
  final HttpClient client;
  final int maxBytes;
  MichaelUpdateDownload({HttpClient? client, this.maxBytes = 512 * 1024 * 1024})
      : client = client ?? HttpClient();

  Future<File> download(MichaelUpdateMetadata metadata, File destination,
      {void Function(int received, int? total)? onProgress}) =>
      downloadUri(metadata.apkUri, metadata.sha256, destination,
          maxBytes: metadata.apkSize ?? maxBytes, onProgress: onProgress);

  Future<File> downloadUri(Uri initialUri, String expectedSha256, File destination, {
    int? maxBytes,
    void Function(int received, int? total)? onProgress,
  }) async {
    if (initialUri.scheme != 'https' || initialUri.host.isEmpty ||
        initialUri.userInfo.isNotEmpty || initialUri.hasFragment ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(expectedSha256)) {
      throw const FormatException('Invalid HTTPS download request');
    }
    final limit = maxBytes ?? this.maxBytes;
    if (limit <= 0 || limit > this.maxBytes) {
      throw const FormatException('Invalid download size limit');
    }
    final temporary = File('${destination.path}.part');
    if (await destination.exists() || await temporary.exists()) {
      throw StateError('Destination already exists');
    }
    IOSink? sink;
    try {
      var uri = initialUri;
      late HttpClientResponse response;
      for (var redirects = 0; ; redirects++) {
        final request = await client.getUrl(uri).timeout(const Duration(seconds: 20));
        request.followRedirects = false;
        response = await request.close().timeout(const Duration(seconds: 30));
        if (![301, 302, 303, 307, 308].contains(response.statusCode)) break;
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>();
        if (redirects >= 5 || location == null) {
          throw const FormatException('Invalid download redirect');
        }
        final next = uri.resolve(location);
        if (next.scheme != 'https' || next.host.isEmpty ||
            next.userInfo.isNotEmpty || next.hasFragment) {
          throw const FormatException('Unsafe download redirect');
        }
        uri = next;
      }
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('Download HTTP ${response.statusCode}');
      }
      final length = response.contentLength;
      if (length > limit) {
        await response.drain<void>();
        throw const FormatException('Download exceeds size limit');
      }
      sink = temporary.openWrite();
      var received = 0;
      await for (final chunk in response.timeout(const Duration(seconds: 60))) {
        received += chunk.length;
        if (received > limit) throw const FormatException('Download exceeds size limit');
        sink.add(chunk);
        onProgress?.call(received, length >= 0 ? length : null);
      }
      await sink.close();
      sink = null;
      if (received == 0 || (length >= 0 && received != length)) {
        throw const FormatException('Incomplete download');
      }
      final digest = await sha256.bind(temporary.openRead()).first;
      if (digest.toString() != expectedSha256.toLowerCase()) {
        throw const FormatException('SHA-256 mismatch');
      }
      return await temporary.rename(destination.path);
    } catch (_) {
      if (sink != null) {
        try { await sink.close(); } catch (_) {}
      }
      if (await temporary.exists()) await temporary.delete();
      rethrow;
    }
  }

  void close() => client.close(force: true);
}
