import 'dart:io';
import 'package:crypto/crypto.dart';
import 'michael_update_metadata.dart';

/// Downloads to a caller-provided temporary file. Never installs an APK.
/// Caller must verify the Android signing certificate before installer handoff.
class MichaelUpdateDownload {
  final HttpClient client;
  final int maxBytes;
  MichaelUpdateDownload({HttpClient? client, this.maxBytes = 512 * 1024 * 1024})
      : client = client ?? HttpClient();

  Future<File> download(MichaelUpdateMetadata metadata, File destination,
      {void Function(int received, int? total)? onProgress}) async {
    if (metadata.apkUri.scheme != 'https') {
      throw const FormatException('HTTPS required');
    }
    final temporary = File('${destination.path}.part');
    if (await destination.exists() || await temporary.exists()) {
      throw StateError('Destination already exists');
    }
    IOSink? sink;
    try {
      var uri = metadata.apkUri;
      late HttpClientResponse response;
      for (var redirects = 0; ; redirects++) {
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        response = await request.close();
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
      if (length > maxBytes) {
        throw const FormatException('APK exceeds size limit');
      }
      sink = temporary.openWrite();
      var received = 0;
      await for (final chunk in response) {
        received += chunk.length;
        if (received > maxBytes) throw const FormatException('APK exceeds size limit');
        sink.add(chunk);
        onProgress?.call(received, length >= 0 ? length : null);
      }
      await sink.close();
      sink = null;
      if (received == 0 || (length >= 0 && received != length)) {
        throw const FormatException('Incomplete APK');
      }
      final digest = await sha256.bind(temporary.openRead()).first;
      if (!metadata.matchesDigest(digest.toString())) {
        throw const FormatException('APK SHA-256 mismatch');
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
