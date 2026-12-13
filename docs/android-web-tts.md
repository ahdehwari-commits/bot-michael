# Android Chrome local speech and continuous voice session

This branch changes only the Android Chrome speech route in the web UI.

## Speech routing

- Android Chrome: calls the browser's local `speechSynthesis` API directly. It does not call `/api/speech` for response audio.
- The page requests `fa-IR`, prefers a Persian voice returned by `getVoices()`, and otherwise lets Android's configured default TTS engine handle the utterance.
- Select AvaCore as Android's preferred text-to-speech engine in system settings before testing.
- A normal Chrome webpage cannot call Android's `TextToSpeech` Java API or force a specific engine package. It can only use the speech interface exposed by Chrome. If Chrome still reports `synthesis-failed`, a native Android bridge/container is required; this branch does not pretend that browser JavaScript can bypass that platform boundary.
- Non-Android browsers retain the existing server TTS route. The web/iPhone server speech endpoint and `api/speech.js` are unchanged.
- Groq remains a chat fallback in `api/chat.js`; it is not used as a TTS fallback.

## Continuous conversation fixes

- Recognition restarts only after the answer playback completes, after a local TTS failure, after a chat error, or when voice replies are disabled.
- The chat request remains busy while the answer is speaking, preventing the recognition service from restarting over TTS.
- Stop/cancel resolves the pending playback wait so the continuous session cannot remain stuck in a busy state.
- Recognition start/end and local TTS start/end/error are recorded as metadata-only diagnostics. Spoken text is not added to diagnostics.

## A55 browser verification

1. Open the branch Preview in Chrome on the Samsung A55.
2. In Android Settings, confirm AvaCore is the preferred Text-to-speech engine and Persian is installed.
3. Start continuous conversation and grant microphone permission.
4. Say `مایکل`, then give a short Persian instruction.
5. Confirm the reply is audible, the report says Android local speech, and diagnostics show `tts_playback_started` followed by `tts_playback_ended`.
6. Confirm listening resumes; say `مایکل` again without reloading the page.
7. If Chrome reports `synthesis-failed`, capture the TTS report. That result means the browser's exposed speech API is not successfully reaching the selected system engine; a native bridge is the next required step.

No production deployment, APK installation, or motor-control activation is part of this branch.
