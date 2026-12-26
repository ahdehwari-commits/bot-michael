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
  });
  test('rejects invalid metadata', () {
    for (final change in <Map<String, dynamic>>[
      {'versionCode': 0}, {'versionCode': '12'}, {'versionName': ''},
      {'sha256': 'abc'}, {'apkUrl': 'http://example.org/a.apk'},
      {'apkUrl': 'https://user@example.org/a.apk'},
      {'apkUrl': 'https://example.org/a.apk#fragment'},
    ]) {
      expect(() => MichaelUpdateMetadata.parse({...valid, ...change}),
          throwsFormatException);
    }
  });
}
