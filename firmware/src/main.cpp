#include <Arduino.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <string>
#include <cstring>

// Michael BLE protocol v1. This firmware intentionally has motor outputs
// DISABLED until the exact NodeMCU board, HW-627/DRV8833 wiring, and motor
// current limits have been physically verified.
static constexpr bool kHardwareMappingVerified = false;
static constexpr bool kMotorOutputsEnabled = false;

static constexpr char kDeviceName[] = "Michael-Robot";
static constexpr char kServiceUuid[] = "7A1E0001-6D7A-4C5B-9D31-6A4D49434841";
static constexpr char kCommandUuid[] = "7A1E0002-6D7A-4C5B-9D31-6A4D49434841";
static constexpr char kHeartbeatUuid[] = "7A1E0003-6D7A-4C5B-9D31-6A4D49434841";
static constexpr char kTelemetryUuid[] = "7A1E0004-6D7A-4C5B-9D31-6A4D49434841";
static constexpr char kSafetyUuid[] = "7A1E0005-6D7A-4C5B-9D31-6A4D49434841";

static constexpr uint32_t kHeartbeatTimeoutMs = 500;
static constexpr uint32_t kTelemetryPeriodMs = 250;

enum class Mode : uint8_t { Stop = 0, Drive = 1, Arm = 2 };
enum class Reason : uint8_t {
  Boot = 0,
  StopCommand = 1,
  LinkLost = 2,
  HeartbeatExpired = 3,
  HardwareNotVerified = 4,
  EmergencyStop = 5,
  InvalidFrame = 6,
  Interlock = 7,
  Ready = 8,
};

struct MotorCommand {
  Mode mode = Mode::Stop;
  int8_t left = 0;
  int8_t right = 0;
  int8_t arm = 0;
  uint8_t sequence = 0;
};

BLEServer* gServer = nullptr;
BLECharacteristic* gTelemetryCharacteristic = nullptr;
BLECharacteristic* gSafetyCharacteristic = nullptr;

portMUX_TYPE gMux = portMUX_INITIALIZER_UNLOCKED;
volatile bool gConnected = false;
volatile bool gHeartbeatSeen = false;
volatile uint32_t gLastHeartbeatMs = 0;
volatile bool gPendingCommand = false;
volatile bool gEmergencyStopLatched = false;
MotorCommand gQueuedCommand;
MotorCommand gActiveCommand;
bool gHaveCommandSequence = false;
uint8_t gLastCommandSequence = 0;
bool gHaveHeartbeatSequence = false;
uint8_t gLastHeartbeatSequence = 0;
uint32_t gLastTelemetryMs = 0;
volatile Reason gReason = Reason::Boot;

static uint8_t crc8(const uint8_t* data, size_t length) {
  uint8_t crc = 0;
  for (size_t i = 0; i < length; ++i) {
    crc ^= data[i];
    for (uint8_t bit = 0; bit < 8; ++bit) {
      crc = (crc & 0x80) ? static_cast<uint8_t>((crc << 1) ^ 0x07)
                         : static_cast<uint8_t>(crc << 1);
    }
  }
  return crc;
}

static bool isNewerSequence(uint8_t candidate, uint8_t previous) {
  return static_cast<int8_t>(candidate - previous) > 0;
}

static bool heartbeatFresh() {
  if (!gHeartbeatSeen) return false;
  return static_cast<uint32_t>(millis() - gLastHeartbeatMs) <=
         kHeartbeatTimeoutMs;
}

// Deliberately inert until the hardware mapping and motor driver implementation
// are verified. Keep the safe no-op behavior for motorless BLE bring-up.
static void stopAllMotors() {
  // TODO(hardware): set all DRV8833 inputs low and disable nSLEEP if wired.
}

static bool applyMotorCommand(const MotorCommand& command) {
  if (!kHardwareMappingVerified || !kMotorOutputsEnabled) return false;
  if (gEmergencyStopLatched || !gConnected || !heartbeatFresh()) return false;
  if (command.mode == Mode::Drive && command.arm != 0) return false;
  if (command.mode == Mode::Arm &&
      (command.left != 0 || command.right != 0)) return false;

  // TODO(hardware): implement verified DRV8833 direction + PWM output.
  // Never enable this path until pinout, driver board, motor current, and
  // wheel/arm mutual exclusion have been tested on the physical robot.
  return false;
}

static void queueStop(Reason reason) {
  portENTER_CRITICAL(&gMux);
  gPendingCommand = false;
  gActiveCommand = MotorCommand{};
  portEXIT_CRITICAL(&gMux);
  stopAllMotors();
  gReason = reason;
}

class MichaelServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer*) override {
    gConnected = true;
    gHeartbeatSeen = false;
    gHaveHeartbeatSequence = false;
    gHaveCommandSequence = false;
    queueStop(Reason::Boot);
  }

  void onDisconnect(BLEServer*) override {
    gConnected = false;
    gHeartbeatSeen = false;
    queueStop(Reason::LinkLost);
    if (gServer) gServer->startAdvertising();
  }
};

class MichaelCharacteristicCallbacks : public BLECharacteristicCallbacks {
 public:
  enum class Kind { Command, Heartbeat, Safety };
  explicit MichaelCharacteristicCallbacks(Kind kind) : kind_(kind) {}

  void onWrite(BLECharacteristic* characteristic) override {
    const std::string value = characteristic->getValue();
    const auto* bytes = reinterpret_cast<const uint8_t*>(value.data());
    const size_t length = value.size();

    if (kind_ == Kind::Command) {
      handleCommand(bytes, length);
    } else if (kind_ == Kind::Heartbeat) {
      handleHeartbeat(bytes, length);
    } else {
      handleSafety(bytes, length);
    }
  }

 private:
  Kind kind_;

  void handleCommand(const uint8_t* b, size_t n) {
    if (n != 8 || b[0] != 1 || b[6] != 0 || crc8(b, 7) != b[7]) {
      gReason = Reason::InvalidFrame;
      queueStop(Reason::InvalidFrame);
      return;
    }

    const uint8_t rawMode = b[2];
    if (rawMode > 2) {
      queueStop(Reason::InvalidFrame);
      return;
    }

    MotorCommand command;
    command.sequence = b[1];
    command.mode = static_cast<Mode>(rawMode);
    command.left = static_cast<int8_t>(b[3]);
    command.right = static_cast<int8_t>(b[4]);
    command.arm = static_cast<int8_t>(b[5]);

    if (command.left < -100 || command.left > 100 ||
        command.right < -100 || command.right > 100 ||
        command.arm < -100 || command.arm > 100) {
      queueStop(Reason::InvalidFrame);
      return;
    }

    if (command.mode == Mode::Stop) {
      if (command.left != 0 || command.right != 0 || command.arm != 0) {
        queueStop(Reason::InvalidFrame);
        return;
      }
      // A valid STOP is always honored, even if its sequence is repeated.
      queueStop(Reason::StopCommand);
      return;
    }

    if (gHaveCommandSequence &&
        !isNewerSequence(command.sequence, gLastCommandSequence)) {
      queueStop(Reason::InvalidFrame);
      return;
    }
    gHaveCommandSequence = true;
    gLastCommandSequence = command.sequence;

    if (!gConnected || !heartbeatFresh()) {
      queueStop(Reason::HeartbeatExpired);
      return;
    }
    if (gEmergencyStopLatched) {
      queueStop(Reason::EmergencyStop);
      return;
    }
    if (!kHardwareMappingVerified || !kMotorOutputsEnabled) {
      queueStop(Reason::HardwareNotVerified);
      return;
    }
    if (command.mode == Mode::Drive && command.arm != 0) {
      queueStop(Reason::Interlock);
      return;
    }
    if (command.mode == Mode::Arm &&
        (command.left != 0 || command.right != 0)) {
      queueStop(Reason::Interlock);
      return;
    }

    portENTER_CRITICAL(&gMux);
    gQueuedCommand = command;
    gPendingCommand = true;
    portEXIT_CRITICAL(&gMux);
  }

  void handleHeartbeat(const uint8_t* b, size_t n) {
    if (n != 3 || b[0] != 1 || crc8(b, 2) != b[2]) {
      queueStop(Reason::InvalidFrame);
      return;
    }
    if (!gConnected) return;
    if (gHaveHeartbeatSequence &&
        !isNewerSequence(b[1], gLastHeartbeatSequence)) {
      queueStop(Reason::InvalidFrame);
      return;
    }
    gHaveHeartbeatSequence = true;
    gLastHeartbeatSequence = b[1];
    gLastHeartbeatMs = millis();
    gHeartbeatSeen = true;
  }

  void handleSafety(const uint8_t* b, size_t n) {
    // Safety frame v1: [version=1, opcode, CRC8].
    // opcode 1 = latch emergency stop; opcode 2 = request clear.
    if (n != 3 || b[0] != 1 || crc8(b, 2) != b[2]) {
      queueStop(Reason::InvalidFrame);
      return;
    }
    if (b[1] == 1) {
      gEmergencyStopLatched = true;
      queueStop(Reason::EmergencyStop);
      return;
    }
    if (b[1] == 2 && gConnected && heartbeatFresh() &&
        gActiveCommand.mode == Mode::Stop) {
      gEmergencyStopLatched = false;
      gReason = Reason::StopCommand;
    }
  }
};

static void updateTelemetry() {
  if (!gConnected || !gTelemetryCharacteristic) return;
  const uint32_t now = millis();
  if (now - gLastTelemetryMs < kTelemetryPeriodMs) return;
  gLastTelemetryMs = now;

  uint8_t flags = 0;
  if (gConnected) flags |= 1 << 0;
  if (heartbeatFresh()) flags |= 1 << 1;
  if (kHardwareMappingVerified) flags |= 1 << 2;
  if (gEmergencyStopLatched) flags |= 1 << 3;
  if (kMotorOutputsEnabled) flags |= 1 << 4;

  // Battery is 0xFFFF until an actual divider is installed and calibrated.
  const uint16_t batteryMv = 0xFFFF;
  uint8_t packet[8] = {
      1,
      flags,
      static_cast<uint8_t>(gActiveCommand.mode),
      static_cast<uint8_t>(gReason),
      static_cast<uint8_t>(batteryMv & 0xFF),
      static_cast<uint8_t>((batteryMv >> 8) & 0xFF),
      gActiveCommand.sequence,
      0,
  };
  packet[7] = crc8(packet, 7);
  gTelemetryCharacteristic->setValue(packet, sizeof(packet));
  gTelemetryCharacteristic->notify();

  if (gSafetyCharacteristic) {
    uint8_t safetyState[3] = {
        1,
        static_cast<uint8_t>(gEmergencyStopLatched ? 1 : 0),
        0,
    };
    safetyState[2] = crc8(safetyState, 2);
    gSafetyCharacteristic->setValue(safetyState, sizeof(safetyState));
  }
}

void setup() {
  Serial.begin(115200);
  stopAllMotors();

  BLEDevice::init(kDeviceName);
  gServer = BLEDevice::createServer();
  gServer->setCallbacks(new MichaelServerCallbacks());

  BLEService* service = gServer->createService(kServiceUuid);

  BLECharacteristic* command = service->createCharacteristic(
      kCommandUuid, BLECharacteristic::PROPERTY_WRITE);
  command->setCallbacks(
      new MichaelCharacteristicCallbacks(MichaelCharacteristicCallbacks::Kind::Command));

  BLECharacteristic* heartbeat = service->createCharacteristic(
      kHeartbeatUuid, BLECharacteristic::PROPERTY_WRITE_NR);
  heartbeat->setCallbacks(
      new MichaelCharacteristicCallbacks(MichaelCharacteristicCallbacks::Kind::Heartbeat));

  gTelemetryCharacteristic = service->createCharacteristic(
      kTelemetryUuid,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY);
  gTelemetryCharacteristic->addDescriptor(new BLE2902());

  gSafetyCharacteristic = service->createCharacteristic(
      kSafetyUuid,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_WRITE);
  gSafetyCharacteristic->setCallbacks(
      new MichaelCharacteristicCallbacks(MichaelCharacteristicCallbacks::Kind::Safety));

  service->start();

  BLEAdvertising* advertising = BLEDevice::getAdvertising();
  advertising->addServiceUUID(kServiceUuid);
  advertising->setScanResponse(true);
  BLEDevice::startAdvertising();

  Serial.println("Michael BLE v1 ready; motor outputs are LOCKED OFF.");
}

void loop() {
  if (!gConnected) {
    queueStop(Reason::LinkLost);
  } else if (!heartbeatFresh()) {
    queueStop(Reason::HeartbeatExpired);
  }

  bool hasPending = false;
  MotorCommand next;
  portENTER_CRITICAL(&gMux);
  if (gPendingCommand) {
    next = gQueuedCommand;
    gPendingCommand = false;
    hasPending = true;
  }
  portEXIT_CRITICAL(&gMux);

  if (hasPending) {
    if (next.mode == Mode::Stop) {
      queueStop(Reason::StopCommand);
    } else if (applyMotorCommand(next)) {
      gActiveCommand = next;
      gReason = Reason::Ready;
    } else {
      queueStop(Reason::HardwareNotVerified);
    }
  }

  updateTelemetry();
  delay(5);
}
