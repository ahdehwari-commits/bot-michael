import 'package:shared_preferences/shared_preferences.dart';

/// Explicit user-controlled gate for requests that send data off-device.
/// Remote access is denied by default, including after a fresh installation.
class MichaelNetworkPolicy {
  MichaelNetworkPolicy._();

  static const String preferenceKey = 'michael.network.remote_access.v1';

  static Future<bool> isRemoteAccessEnabled() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return preferences.getBool(preferenceKey) ?? false;
    } catch (_) {
      // A missing preference channel must fail closed.
      return false;
    }
  }

  static Future<void> setRemoteAccessEnabled(bool enabled) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setBool(preferenceKey, enabled);
    if (!saved) throw StateError('ذخیره سیاست دسترسی شبکه تأیید نشد.');
  }

  static Future<void> requireRemoteAccess(String purpose) async {
    if (!await isRemoteAccessEnabled()) {
      throw StateError(
        'حالت آفلاین فعال است؛ برای $purpose ابتدا اجازه اتصال ابری را در مایکل فعال کن.',
      );
    }
  }
}
