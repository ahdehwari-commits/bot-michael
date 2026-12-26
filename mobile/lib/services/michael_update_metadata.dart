/// Metadata validation for a future user-confirmed Android update flow.
/// This does not download or install APKs. A trusted signature must also be
/// verified on the device before handing any APK to Android.
class MichaelUpdateMetadata {
  final int versionCode;
  final String versionName;
  final String sha256;
  final Uri apkUri;

  const MichaelUpdateMetadata._(
    this.versionCode, this.versionName, this.sha256, this.apkUri,
  );

  factory MichaelUpdateMetadata.parse(Map<String, dynamic> json) {
    final code = json['versionCode'];
    final name = json['versionName'];
    final hash = json['sha256'];
    final url = json['apkUrl'];
    if (code is! int || code < 1 ||
        name is! String || name.trim().isEmpty ||
        hash is! String || !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(hash) ||
        url is! String) {
      throw const FormatException('Invalid update metadata');
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasFragment) {
      throw const FormatException('Invalid update URL');
    }
    return MichaelUpdateMetadata._(code, name, hash.toLowerCase(), uri);
  }

  bool isNewerThan(int installedVersionCode) => versionCode > installedVersionCode;
  bool matchesDigest(String digest) => sha256 == digest.toLowerCase();
}
