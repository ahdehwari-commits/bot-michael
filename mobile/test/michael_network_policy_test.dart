import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:michael_mobile/services/michael_network_policy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('remote access is denied by default', () async {
    expect(await MichaelNetworkPolicy.isRemoteAccessEnabled(), isFalse);
    await expectLater(
      MichaelNetworkPolicy.requireRemoteAccess('آزمایش شبکه'),
      throwsA(isA<StateError>()),
    );
  });

  test('remote access requires an explicit persisted opt-in', () async {
    await MichaelNetworkPolicy.setRemoteAccessEnabled(true);
    expect(await MichaelNetworkPolicy.isRemoteAccessEnabled(), isTrue);
    await expectLater(
      MichaelNetworkPolicy.requireRemoteAccess('آزمایش شبکه'),
      completes,
    );
    await MichaelNetworkPolicy.setRemoteAccessEnabled(false);
    expect(await MichaelNetworkPolicy.isRemoteAccessEnabled(), isFalse);
    await expectLater(
      MichaelNetworkPolicy.requireRemoteAccess('آزمایش شبکه'),
      throwsA(isA<StateError>()),
    );
  });
}
