import 'package:flutter_test/flutter_test.dart';
import '../lib/services/michael_update_metadata.dart';

void main() {
  final valid = <String, dynamic>{
    'versionCode': 12,
    'versionName': '1.2',
    'sha256': List.filled(64, 'A').join(),
    'apkUrl': 'https://example.org/michael.apk',
  };
  test('compares versions and normalizes digest', () {
    final metadata = MichaelUpdateMetadata.parse(valid);
    expect(metadata.isNewerThan(11), isTrue);
    expect(metadata.isNewerThan(12), isFalse);
    expect(metadata.isNewerThan(13), isFalse);
    expect(metadata.matchesDigest(List.filled(64, 'a').join()), isTrue);
    expect(metadata.matchesDigest('bad'), isFalse);
    expect(metadata.hasDelta, isFalse);
    expect(metadata.apkUri, Uri.parse('https://example.org/michael.apk'));
    expect(metadata.versionCode, 12);
  });
  test('accepts legacy universal delta metadata and normalizes hashes', () {
    final metadata = MichaelUpdateMetadata.parse({
      ...valid,
      'apkSize': 100000,
      'baseVersionCode': 11,
      'baseSha256': List.filled(64, 'B').join(),
      'deltaUrl': 'https://example.org/michael.mdel',
      'deltaSha256': List.filled(64, 'C').join(),
      'deltaSize': 20000,
      'targetSize': 100000,
    });
    expect(metadata.hasDelta, isTrue);
    expect(metadata.baseVersionCode, 11);
    expect(metadata.deltaSize, 20000);
    expect(metadata.targetSize, 100000);
  });
  test('selects the matching ABI package and keeps universal fallback', () {
    final metadata = MichaelUpdateMetadata.parse({
      ...valid,
      'apkSize': 100000,
      'variants': {
        'arm64-v8a': {
          'versionCode': 2007,
          'apkUrl': 'https://example.org/michael-arm64.apk',
          'sha256': List.filled(64, 'D').join(),
          'apkSize': 50000,
          'baseVersionCode': 11,
          'baseSha256': List.filled(64, 'B').join(),
          'deltaUrl': 'https://example.org/michael-arm64.mdel',
          'deltaSha256': List.filled(64, 'E').join(),
          'deltaSize': 8000,
          'targetSize': 50000,
        },
      },
    }, abi: 'arm64-v8a');
    expect(metadata.versionCode, 2007);
    expect(metadata.apkUri.toString(), 'https://example.org/michael-arm64.apk');
    expect(metadata.apkSize, 50000);
    expect(metadata.deltaSize, 8000);
    expect(metadata.hasDelta, isTrue);

    expect(() => MichaelUpdateMetadata.parse({
      ...valid,
      'variants': {
        'arm64-v8a': {
          'versionCode': 2007,
          'apkUrl': 'https://example.org/michael-arm64.apk',
          'sha256': List.filled(64, 'D').join(),
          'apkSize': 50000,
        },
      },
    }, abi: 'armeabi-v7a'), throwsFormatException);
  });

  test('rejects incomplete or cross-ABI variant metadata', () {
    expect(() => MichaelUpdateMetadata.parse({
      ...valid,
      'variants': {
        'arm64-v8a': {
          'versionCode': 2007,
          'apkUrl': 'https://example.org/michael-arm64.apk',
          'sha256': List.filled(64, 'D').join(),
          'apkSize': 50000,
          'deltaUrl': 'https://example.org/michael-arm64.mdel',
        },
      },
    }, abi: 'arm64-v8a'), throwsFormatException);
    expect(() => MichaelUpdateMetadata.parse({
      ...valid,
      'variants': {
        'arm64-v8a': {
          'versionCode': 2007,
          'apkUrl': 'https://example.org/michael-arm64.apk',
          'sha256': List.filled(64, 'D').join(),
          'apkSize': 50000,
          'baseVersionCode': 11,
          'baseSha256': List.filled(64, 'B').join(),
          'deltaUrl': 'https://example.org/michael-arm64.mdel',
          'deltaSha256': List.filled(64, 'E').join(),
          'deltaSize': 50000,
          'targetSize': 50000,
        },
      },
    }, abi: 'arm64-v8a'), throwsFormatException);
  });

  test('does not inherit a universal delta into a full-only ABI variant', () {
    final metadata = MichaelUpdateMetadata.parse({
      ...valid,
      'apkSize': 100000,
      'baseVersionCode': 11,
      'baseSha256': List.filled(64, 'B').join(),
      'deltaUrl': 'https://example.org/universal.mdel',
      'deltaSha256': List.filled(64, 'C').join(),
      'deltaSize': 20000,
      'targetSize': 100000,
      'variants': {
        'arm64-v8a': {
          'versionCode': 2012,
          'apkUrl': 'https://example.org/arm64.apk',
          'sha256': List.filled(64, 'D').join(),
          'apkSize': 50000,
        },
      },
    }, abi: 'arm64-v8a');
    expect(metadata.versionCode, 2012);
    expect(metadata.hasDelta, isFalse);
    expect(metadata.apkUri.toString(), 'https://example.org/arm64.apk');
  });

  test('rejects invalid metadata and non-smaller or incomplete deltas', () {
    for (final change in <Map<String, dynamic>>[
      {'versionCode': 0}, {'versionCode': '12'}, {'versionName': ''},
      {'sha256': 'abc'}, {'apkUrl': 'http://example.org/a.apk'},
      {'apkUrl': 'https://user@example.org/a.apk'},
      {'apkUrl': 'https://example.org/a.apk#fragment'},
      {'baseVersionCode': 11},
      {
        'apkSize': 100000, 'baseVersionCode': 11,
        'baseSha256': List.filled(64, 'B').join(),
        'deltaUrl': 'https://example.org/michael.mdel',
        'deltaSha256': List.filled(64, 'C').join(),
        'deltaSize': 100000, 'targetSize': 100000,
      },
      {
        'apkSize': 100000, 'baseVersionCode': 12,
        'baseSha256': List.filled(64, 'B').join(),
        'deltaUrl': 'https://example.org/michael.mdel',
        'deltaSha256': List.filled(64, 'C').join(),
        'deltaSize': 1000, 'targetSize': 100000,
      },
    ]) {
      expect(() => MichaelUpdateMetadata.parse({...valid, ...change}),
          throwsFormatException);
    }
  });
}
