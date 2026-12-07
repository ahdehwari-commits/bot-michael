import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_safety_supervisor.dart';
import 'package:michael_mobile/services/robot_command_parser.dart';

void main() {
  const supervisor = MichaelSafetySupervisor();
  final now = DateTime.utc(2026, 12, 7, 12);

  MichaelSafetyContext ready({
    bool driveActive = false,
    bool armActive = false,
    bool emergencyStopLatched = false,
    bool hardwareMappingVerified = true,
    bool linkConnected = true,
    DateTime? lastHeartbeat,
  }) =>
      MichaelSafetyContext(
        hardwareMappingVerified: hardwareMappingVerified,
        linkConnected: linkConnected,
        emergencyStopLatched: emergencyStopLatched,
        driveActive: driveActive,
        armActive: armActive,
        lastHeartbeat: lastHeartbeat ?? now,
      );

  test('stop is always accepted and requests stop path', () {
    final result = supervisor.evaluate(
      const MichaelCommand(MichaelCommandType.stop),
      context: ready(
        hardwareMappingVerified: false,
        linkConnected: false,
        emergencyStopLatched: true,
      ),
      now: now,
    );
    expect(result.allowed, isTrue);
    expect(result.mustStop, isTrue);
    expect(result.reason, 'stop_command');
  });

  test('motion is denied until hardware mapping is verified', () {
    final result = supervisor.evaluate(
      const MichaelCommand(MichaelCommandType.moveForward),
      context: ready(hardwareMappingVerified: false),
      now: now,
    );
    expect(result.allowed, isFalse);
    expect(result.reason, 'hardware_mapping_not_verified');
  });

  test('motion is denied when Bluetooth link is disconnected', () {
    final result = supervisor.evaluate(
      const MichaelCommand(MichaelCommandType.moveForward),
      context: ready(linkConnected: false),
      now: now,
    );
    expect(result.allowed, isFalse);
    expect(result.mustStop, isTrue);
  });

  test('motion is denied when heartbeat is older than timeout', () {
    final result = supervisor.evaluate(
      const MichaelCommand(MichaelCommandType.moveForward),
      context: ready(lastHeartbeat: now.subtract(const Duration(seconds: 1))),
      now: now,
    );
    expect(result.allowed, isFalse);
    expect(result.reason, 'heartbeat_missing_or_stale');
  });

  test('arm and wheel actions are mutually exclusive', () {
    final armWhileDriving = supervisor.evaluate(
      const MichaelCommand(MichaelCommandType.armUp),
      context: ready(driveActive: true),
      now: now,
    );
    final driveWhileArmMoving = supervisor.evaluate(
      const MichaelCommand(MichaelCommandType.moveForward),
      context: ready(armActive: true),
      now: now,
    );
    expect(armWhileDriving.allowed, isFalse);
    expect(driveWhileArmMoving.allowed, isFalse);
  });

  test('fresh, verified and connected command is approved', () {
    final result = supervisor.evaluate(
      const MichaelCommand(MichaelCommandType.moveForward),
      context: ready(),
      now: now,
    );
    expect(result.allowed, isTrue);
    expect(result.mustStop, isFalse);
    expect(result.reason, 'approved');
  });
}
