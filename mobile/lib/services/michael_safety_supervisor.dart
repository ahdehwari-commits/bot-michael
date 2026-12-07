import 'robot_command_parser.dart';

/// A read-only safety gate for deciding whether a parsed command may be
/// forwarded to a hardware adapter. This class does not drive motors.
class MichaelSafetyContext {
  const MichaelSafetyContext({
    required this.hardwareMappingVerified,
    required this.linkConnected,
    required this.emergencyStopLatched,
    required this.driveActive,
    required this.armActive,
    this.lastHeartbeat,
  });

  final bool hardwareMappingVerified;
  final bool linkConnected;
  final bool emergencyStopLatched;
  final bool driveActive;
  final bool armActive;
  final DateTime? lastHeartbeat;
}

class MichaelSafetyDecision {
  const MichaelSafetyDecision({
    required this.allowed,
    required this.mustStop,
    required this.reason,
  });

  final bool allowed;

  /// True means the caller should request the adapter's stop/disable path.
  final bool mustStop;
  final String reason;
}

/// Conservative command gate. Keep this between command parsing and the
/// hardware adapter; never let an LLM call this as a direct motor interface.
class MichaelSafetySupervisor {
  const MichaelSafetySupervisor({
    this.heartbeatTimeout = const Duration(milliseconds: 500),
  });

  final Duration heartbeatTimeout;

  MichaelSafetyDecision evaluate(
    MichaelCommand command, {
    required MichaelSafetyContext context,
    DateTime? now,
  }) {
    // Stop is always the highest-priority logical command.
    if (command.type == MichaelCommandType.stop) {
      return const MichaelSafetyDecision(
        allowed: true,
        mustStop: true,
        reason: 'stop_command',
      );
    }

    if (!context.hardwareMappingVerified) {
      return const MichaelSafetyDecision(
        allowed: false,
        mustStop: true,
        reason: 'hardware_mapping_not_verified',
      );
    }

    if (!context.linkConnected) {
      return const MichaelSafetyDecision(
        allowed: false,
        mustStop: true,
        reason: 'hardware_link_disconnected',
      );
    }

    if (context.emergencyStopLatched) {
      return const MichaelSafetyDecision(
        allowed: false,
        mustStop: true,
        reason: 'emergency_stop_latched',
      );
    }

    final heartbeat = context.lastHeartbeat;
    final currentTime = now ?? DateTime.now();
    if (heartbeat == null ||
        currentTime.difference(heartbeat) > heartbeatTimeout ||
        currentTime.isBefore(heartbeat)) {
      return const MichaelSafetyDecision(
        allowed: false,
        mustStop: true,
        reason: 'heartbeat_missing_or_stale',
      );
    }

    final isArmCommand = command.type == MichaelCommandType.armUp ||
        command.type == MichaelCommandType.armDown;
    final isDriveCommand = command.type == MichaelCommandType.moveForward ||
        command.type == MichaelCommandType.moveBackward ||
        command.type == MichaelCommandType.turnLeft ||
        command.type == MichaelCommandType.turnRight ||
        command.type == MichaelCommandType.rotate;

    if (isArmCommand && context.driveActive) {
      return const MichaelSafetyDecision(
        allowed: false,
        mustStop: true,
        reason: 'arm_drive_interlock',
      );
    }

    if (isDriveCommand && context.armActive) {
      return const MichaelSafetyDecision(
        allowed: false,
        mustStop: true,
        reason: 'drive_arm_interlock',
      );
    }

    return const MichaelSafetyDecision(
      allowed: true,
      mustStop: false,
      reason: 'approved',
    );
  }
}
