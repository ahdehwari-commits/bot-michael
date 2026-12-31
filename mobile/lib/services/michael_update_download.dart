import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'michael_update_metadata.dart';

/// Crash-safe HTTPS downloader. Partial bytes and validator metadata survive
/// failures and app restarts; only verified files are promoted to destination.
class MichaelUpdateDownload {
  final HttpClient client;
  final int maxBytes;

  MichaelUpdateDownload({HttpClient? client, this.maxBytes = 512 * 1024 * 1024})
      : client = client ?? HttpClient();

  Future<File> download(MichaelUpdateMetadata metadata, File destination,
          {void Function(int received, int? total)? onProgress}) =>
      downloadUri(metadata.apkUri, metadata.sha256, destination,
          maxBytes: metadata.apkSize ?? maxBytes, onProgress: onProgress);

  Future<File> downloadUri(Uri initialUri, String expectedSha256, File destination,
      {int? maxBytes, void Function(int received, int? total)? onProgress}) async {
    if (initialUri.scheme != 'https' || initialUri.host.isEmpty ||
        initialUri.userInfo.isNotEmpty || initialUri.hasFragment ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(expectedSha256)) {
      throw const FormatException('Invalid HTTPS download request');
    }
    final limit = maxBytes ?? this.maxBytes;
    if (limit <= 0 || limit > this.maxBytes) {
      throw const FormatException('Invalid download size limit');
    }

    final part = File('\${destination.path}.part');
    final stateFile = File('\${part.path}.json');
    if (await destination.exists()) throw StateError('Destination already exists');
    await destination.parent.create(recursive: true);

    Map<String, dynamic>? state;
    if (await part.exists() && await stateFile.exists()) {
      try {
        final value = jsonDecode(await stateFile.readAsString());
        if (value is Map<String, dynamic> &&
            value['url'] == initialUri.toString() &&
            value['sha256'] == expectedSha256.toLowerCase() &&
            value['maxBytes'] == limit) {
          state = value;
        }
      } catch (_) {}
    }

    var offset = await part.exists() ? await part.length() : 0;
    if (offset > limit || state == null) {
      await _discard(part, stateFile);
      offset = 0;
      state = null;
    }

    final validator = _validator(state);
    if (offset > 0 && validator == null) {
      await _discard(part, stateFile);
      offset = 0;
      state = null;
    }

    final knownTotal = state?['totalBytes'];
    if (offset > 0 && knownTotal is int && offset == knownTotal) {
      if (await _matches(part, expectedSha256)) {
        await part.rename(destination.path);
        await _delete(stateFile);
        onProgress?.call(offset, knownTotal);
        return destination;
      }
      await _discard(part, stateFile);
      offset = 0;
      state = null;
    }

    IOSink? sink;
    try {
      var uri = initialUri;
      late HttpClientResponse response;
      for (var redirects = 0; ; redirects++) {
        final request = await client.getUrl(uri).timeout(const Duration(seconds: 20));
        request.followRedirects = false;
        if (offset > 0) {
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
          request.headers.set(HttpHeaders.ifRangeHeader, validator!);
        }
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

      final status = response.statusCode;
      if (status == HttpStatus.requestedRangeNotSatisfiable && offset > 0) {
        final range = response.headers.value(HttpHeaders.contentRangeHeader);
        await response.drain<void>();
        final match = range == null ? null : RegExp(r'^bytes \*/(\d+)$').firstMatch(range);
        final length = match == null ? null : int.tryParse(match.group(1)!);
        if (length == offset && await _matches(part, expectedSha256)) {
          await part.rename(destination.path);
          await _delete(stateFile);
          onProgress?.call(offset, length);
          return destination;
        }
        await _discard(part, stateFile);
        throw const HttpException('Resume range rejected; retry starts cleanly');
      }
      if (status != HttpStatus.ok && status != HttpStatus.partialContent) {
        await response.drain<void>();
        throw HttpException('Download HTTP $status');
      }

      var append = offset > 0 && status == HttpStatus.partialContent;
      int? total;
      if (status == HttpStatus.partialContent) {
        final value = response.headers.value(HttpHeaders.contentRangeHeader);
        final match = value == null ? null :
            RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$').firstMatch(value);
        final start = match == null ? null : int.tryParse(match.group(1)!);
        final end = match == null ? null : int.tryParse(match.group(2)!);
        total = match == null || match.group(3) == '*' ? null : int.tryParse(match.group(3)!);
        if (match == null || start != (append ? offset : 0) || end == null ||
            end < start! || (total != null && end >= total) ||
            (response.contentLength >= 0 && end - start + 1 != response.contentLength)) {
          await response.drain<void>();
          throw const FormatException('Invalid Content-Range; refusing to append');
        }
      } else {
        // A 200 after Range/If-Range is a new complete representation: overwrite.
        append = false;
        offset = 0;
        total = response.contentLength >= 0 ? response.contentLength : null;
      }

      final responseLength = response.contentLength;
      if ((total != null && total > limit) ||
          (responseLength >= 0 && responseLength > limit)) {
        await response.drain<void>();
        throw const FormatException('Download exceeds size limit');
      }

      final etag = response.headers.value(HttpHeaders.etagHeader);
      final lastModified = response.headers.value(HttpHeaders.lastModifiedHeader);
      final strongEtag = _strongEtag(etag);
      final responseValidator = strongEtag ?? lastModified;
      if (append && responseValidator != null && responseValidator != validator) {
        await response.drain<void>();
        throw const FormatException('Download validator changed during resume');
      }
      // Use explicit nullable-map guards for compatibility with the pinned Dart parser.
      await _writeState(stateFile, {
        'url': initialUri.toString(),
        'sha256': expectedSha256.toLowerCase(),
        'maxBytes': limit,
        'etag': strongEtag ?? (append && state != null ? state['etag'] : null),
        'lastModified': lastModified ?? (append && state != null ? state['lastModified'] : null),
        'totalBytes': total ?? (append && state != null ? state['totalBytes'] : null),
      });

      sink = part.openWrite(mode: append ? FileMode.append : FileMode.write);
      var receivedThisRequest = 0;
      await for (final chunk in response.timeout(const Duration(seconds: 60))) {
        receivedThisRequest += chunk.length;
        final received = (append ? offset : 0) + receivedThisRequest;
        if (received > limit || (total != null && received > total)) {
          throw const FormatException('Download exceeds declared size');
        }
        sink.add(chunk);
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;

      final received = await part.length();
      if (received == 0 || (total != null && received != total) ||
          (responseLength >= 0 && receivedThisRequest != responseLength)) {
        throw const FormatException('Incomplete download; partial data retained');
      }
      if (!await _matches(part, expectedSha256)) {
        await _discard(part, stateFile);
        throw const FormatException('SHA-256 mismatch; partial file discarded');
      }
      await part.rename(destination.path);
      await _delete(stateFile);
      onProgress?.call(received, total ?? received);
      return destination;
    } catch (_) {
      if (sink != null) {
        try {
          await sink.flush();
          await sink.close();
        } catch (_) {}
      }
      // Do not delete partial data: a later call can resume from this byte.
      rethrow;
    }
  }

  /// Keep resume files beside the destination inside app-owned storage.
  static File partialFileFor(File destination) =>
      File('${destination.path}.part');

  static File stateFileFor(File destination) =>
      File('${destination.path}.part.json');

  static File temporaryStateFileFor(File stateFile) =>
      File('${stateFile.path}.new');

  static String? _strongEtag(String? value) {
    if (value == null || value.trim().isEmpty || value.trim().startsWith('W/')) return null;
    return value.trim();
  }

  static String? _validator(Map<String, dynamic>? state) {
    if (state == null) return null;
    return _strongEtag(state['etag'] as String?) ?? state['lastModified'] as String?;
  }

  static Future<bool> _matches(File file, String expected) async {
    if (!await file.exists()) return false;
    final digest = (await sha256.bind(file.openRead()).first).toString();
    return digest == expected.toLowerCase();
  }

  static Future<void> _writeState(File file, Map<String, dynamic> value) async {
    final next = File('\${file.path}.new');
    await next.writeAsString(jsonEncode(value), flush: true);
    await _delete(file);
    await next.rename(file.path);
  }

  static Future<void> _delete(File file) async {
    if (await file.exists()) await file.delete();
  }

  static Future<void> _discard(File part, File state) async {
    await _delete(part);
    await _delete(state);
  }

  void close() => client.close(force: true);
}
