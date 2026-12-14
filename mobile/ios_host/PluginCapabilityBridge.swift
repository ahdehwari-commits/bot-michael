import AVFoundation
import CoreBluetooth
import CoreLocation
import CoreMotion
import Flutter
import LocalAuthentication
import UIKit

/// Source template for the future Flutter iOS Runner.
/// This file is not compiled until copied into a generated ios/Runner project
/// and registered from AppDelegate.
final class MichaelPluginCapabilityBridge: NSObject, CLLocationManagerDelegate, CBCentralManagerDelegate {
    private let channelName = "com.michael.robot/plugin_capabilities"
    private let motion = CMMotionManager()
    private var locationManager: CLLocationManager?
    private var centralManager: CBCentralManager?
    private var pendingLocationResult: FlutterResult?
    private var pendingLocationCapability: String?
    private var pendingBluetoothResult: FlutterResult?

    func register(with messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else {
                result(FlutterError(code: "BRIDGE_UNAVAILABLE", message: nil, details: nil))
                return
            }
            switch call.method {
            case "inspectCapability":
                guard let args = call.arguments as? [String: Any],
                      let capability = args["capabilityId"] as? String else {
                    result(FlutterError(code: "INVALID_ARGUMENT", message: "capabilityId is required", details: nil))
                    return
                }
                result(self.inspect(capability))
            case "requestCapability":
                guard let args = call.arguments as? [String: Any],
                      let capability = args["capabilityId"] as? String else {
                    result(FlutterError(code: "INVALID_ARGUMENT", message: "capabilityId is required", details: nil))
                    return
                }
                self.request(capability, result: result)
            case "releasePluginResources":
                self.releaseResources()
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    private func inspect(_ capability: String) -> String {
        switch capability {
        case "camera.capture":
            return authorization(AVCaptureDevice.authorizationStatus(for: .video))
        case "microphone.capture":
            return authorization(AVCaptureDevice.authorizationStatus(for: .audio))
        case "speaker.playback":
            return "available"
        case "sensors.accelerometer":
            return motion.isAccelerometerAvailable ? "available" : "unsupported"
        case "sensors.gyroscope":
            return motion.isGyroAvailable ? "available" : "unsupported"
        case "sensors.magnetometer":
            return motion.isMagnetometerAvailable ? "available" : "unsupported"
        case "location.approximate", "location.precise":
            guard CLLocationManager.locationServicesEnabled() else { return "restricted" }
            switch CLLocationManager.authorizationStatus() {
            case .authorizedAlways, .authorizedWhenInUse:
                if capability == "location.precise", #available(iOS 14.0, *),
                   CLLocationManager().accuracyAuthorization != .fullAccuracy {
                    return "restricted"
                }
                return "available"
            case .notDetermined: return "permission_required"
            case .denied: return "denied"
            case .restricted: return "restricted"
            @unknown default: return "unavailable"
            }
        case "bluetooth.scan", "bluetooth.connect":
            if #available(iOS 13.1, *) {
                switch CBManager.authorization {
                case .allowedAlways: return "available"
                case .notDetermined: return "permission_required"
                case .denied: return "denied"
                case .restricted: return "restricted"
                @unknown default: return "unavailable"
                }
            }
            return "unavailable"
        case "device.flashlight":
            return AVCaptureDevice.default(for: .video)?.hasTorch == true ? "available" : "unsupported"
        case "device.vibration":
            return "available"
        case "device.battery.read":
            UIDevice.current.isBatteryMonitoringEnabled = true
            return "available"
        case "security.biometric.prompt":
            let context = LAContext()
            var error: NSError?
            return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
                ? "available" : "unsupported"
        default:
            return "unsupported"
        }
    }

    private func request(_ capability: String, result: @escaping FlutterResult) {
        switch capability {
        case "camera.capture":
            guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil else {
                result("restricted"); return
            }
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { result(granted ? "available" : "denied") }
            }
        case "microphone.capture":
            guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
                result("restricted"); return
            }
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { result(granted ? "available" : "denied") }
            }
        case "location.approximate", "location.precise":
            guard Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil else {
                result("restricted"); return
            }
            let status = CLLocationManager.authorizationStatus()
            if status == .authorizedAlways || status == .authorizedWhenInUse {
                if capability == "location.precise", #available(iOS 14.0, *),
                   CLLocationManager().accuracyAuthorization != .fullAccuracy {
                    result("restricted")
                } else {
                    result("available")
                }
                return
            }
            if status == .denied { result("denied"); return }
            if status == .restricted { result("restricted"); return }
            if pendingLocationResult != nil { result("unavailable"); return }
            pendingLocationResult = result
            pendingLocationCapability = capability
            let manager = CLLocationManager()
            locationManager = manager
            manager.delegate = self
            manager.requestWhenInUseAuthorization()
        case "bluetooth.scan", "bluetooth.connect":
            guard Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil else {
                result("restricted"); return
            }
            if pendingBluetoothResult != nil { result("unavailable"); return }
            pendingBluetoothResult = result
            centralManager = CBCentralManager(delegate: self, queue: .main)
        case "sensors.accelerometer":
            result(motion.isAccelerometerAvailable ? "available" : "unsupported")
        case "sensors.gyroscope":
            result(motion.isGyroAvailable ? "available" : "unsupported")
        case "sensors.magnetometer":
            result(motion.isMagnetometerAvailable ? "available" : "unsupported")
        case "speaker.playback", "device.vibration":
            result("available")
        case "device.battery.read":
            UIDevice.current.isBatteryMonitoringEnabled = true
            result("available")
        case "device.flashlight":
            result(AVCaptureDevice.default(for: .video)?.hasTorch == true ? "available" : "unsupported")
        case "security.biometric.prompt":
            let context = LAContext()
            var error: NSError?
            guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
                result("unsupported"); return
            }
            if context.biometryType == .faceID,
               Bundle.main.object(forInfoDictionaryKey: "NSFaceIDUsageDescription") == nil {
                result("restricted"); return
            }
            context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "تأیید دسترسی افزونه در مایکل"
            ) { success, _ in
                DispatchQueue.main.async { result(success ? "available" : "denied") }
            }
        default:
            result("unsupported")
        }
    }

    private func authorization(_ status: AVAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "available"
        case .notDetermined: return "permission_required"
        case .denied: return "denied"
        case .restricted: return "restricted"
        @unknown default: return "unavailable"
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        completeLocationAuthorization(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        completeLocationAuthorization(status)
    }

    private func completeLocationAuthorization(_ status: CLAuthorizationStatus) {
        guard let result = pendingLocationResult else { return }
        let requestedCapability = pendingLocationCapability
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            pendingLocationResult = nil
            pendingLocationCapability = nil
            if requestedCapability == "location.precise", #available(iOS 14.0, *),
               locationManager?.accuracyAuthorization != .fullAccuracy {
                result("restricted")
            } else {
                result("available")
            }
        case .denied:
            pendingLocationResult = nil; pendingLocationCapability = nil; result("denied")
        case .restricted:
            pendingLocationResult = nil; pendingLocationCapability = nil; result("restricted")
        case .notDetermined:
            break
        @unknown default:
            pendingLocationResult = nil; pendingLocationCapability = nil; result("unavailable")
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard let result = pendingBluetoothResult else { return }
        switch central.state {
        case .poweredOn:
            pendingBluetoothResult = nil; result("available")
        case .unauthorized:
            pendingBluetoothResult = nil; result("denied")
        case .unsupported:
            pendingBluetoothResult = nil; result("unsupported")
        case .poweredOff, .resetting:
            pendingBluetoothResult = nil; result("unavailable")
        case .unknown:
            break
        @unknown default:
            pendingBluetoothResult = nil; result("unavailable")
        }
    }

    private func releaseResources() {
        if let pendingLocationResult {
            self.pendingLocationResult = nil
            pendingLocationCapability = nil
            pendingLocationResult("unavailable")
        }
        if let pendingBluetoothResult {
            self.pendingBluetoothResult = nil
            pendingBluetoothResult("unavailable")
        }
        motion.stopAccelerometerUpdates()
        motion.stopGyroUpdates()
        motion.stopMagnetometerUpdates()
        centralManager?.stopScan()
        centralManager = nil
        locationManager?.stopUpdatingLocation()
        locationManager = nil
    }
}
