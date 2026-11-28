# Michael Android 0.3.0 — Voice, Vision and Hardware Lab

This branch is a software-only model. No physical controller, HC-05, Arduino, camera stream or real IMU is connected.

- Preserve Flutter Android app and current voice/TTS architecture.
- Do not modify web/iPhone, production aliases, or main.
- Keep local Piper/Sherpa voices and Android TTS + cloud speech fallback; Groq credentials remain server-side.
- Hardware commands stay simulated until controller input voltage, polarity and contact logic are measured.
- Three motor channels have six momentary actions; arm up/down wiring remains unknown.
- Proposed Arduino Nano + HC-05 classic Bluetooth bridge.
- Charger profiles: 5 V/2 A, 9 V/2 A, 12 V/1.6 A; alternative negotiated profiles, not simultaneous rails. Four AA cells are alternate source; never parallel sources.
- Controller-side watchdog must release outputs on Bluetooth loss.
- Target turns: 45, 90, 180, 360 degrees; coast compensation requires physical calibration.
- Rear camera primary; front camera optional. Concurrent A55 streams require device testing.
- Initial labels: person, table, chair, pillow, television, generic obstacle.
- Vision pipeline: frames -> detection/tracking -> monocular depth -> calibration -> relative object map. Monocular depth is approximate; simulator distances are placeholders.
- User-added wake aliases are stored locally; alias matching does not train acoustic recognition. Current speech_to_text listener is foreground-only, not true always-on offline wake detection.
- Not implemented: Bluetooth SPP, Arduino firmware, real camera inference, depth calibration, background wake-word model, physical angle accuracy.
- Test plan: parser unit tests, simulated motion/stop/search, A55 colloquial wake tests, then physical electrical measurements and watchdog verification before motor tests.


## Vision geometry model added in 0.3.0
- Camera calibration helper computes horizontal bearing from normalized image boxes.
- Known-size pinhole range estimates are supported when object width and focal length are known.
- Relative monocular depth converts to approximate meters only after reference-distance calibration.
- These are geometry/calibration utilities, not an object-detection or depth neural network. Actual camera capture and ML inference remain pending.
