# Michael Identity & Persona Architecture

## Decision

Identity is a host capability, not a standalone UI plugin. The host owns the
active identity and persistence; signed plugins may provide candidate profile
data. This keeps persona switching independent from APK releases after the
host capability is installed.

## Profile schema v1

A profile contains presentation and conversation-style fields:

- `id`, `name`, `role`, `wakePhrase`, `greeting`, `language`
- `tone`, `humor`, `answerStyle`, `behavior`
- `preferredVoiceEngine` (a preference hint, not a guarantee of installed voice)

The profile is JSON data, not executable code. The host validates every field,
limits lengths, persists the selected profile separately from plugin storage,
and falls back to the built-in Persian identity if stored data is malformed.

## Trust boundaries

A persona cannot:
- grant microphone, camera, Bluetooth, file, network, or robot permissions;
- change strict-offline/cloud policy or bypass plugin consent;
- override host safety checks or system instructions;
- make an unsupported TTS engine or wake-word model appear installed.

The host must treat profile text as untrusted style/context data. It must never
insert a persona's `behavior` field as a privileged system instruction.

## Wake phrase and voice

Changing the displayed assistant name and greeting is data-only once all UI
surfaces consume the active profile. Changing the actual wake phrase is
conditional: the current listener uses Android speech recognition and a list
of recognized aliases; it is not a dedicated custom wake-word model. A profile
wake phrase must be wired into that alias matcher, and reliable always-on
custom wake detection may still require a compatible local wake-word engine.

Voice selection is a preference hint. The host must verify that the requested
engine and voice pack are installed before using it. Existing TTS priority and
offline policy remain authoritative.

## Current implementation boundary

Implemented in this change:
- validated profile model and versioned persistent store;
- host API `activateIdentityProfile(pluginId)` that accepts only an enabled plugin declaring `identity.profile.apply`, checks the profile file against the signed package checksum, validates the JSON, and persists the active profile;
- host API `resetIdentityProfile()` to restore the built-in profile;
- safe built-in identity fallback;
- tests for defaults, apply/reload, validation and reset;
- example Balochi-teacher profile and architecture documentation.

Not yet wired:
- profile discovery/activation UI in Plugin Manager;
- automatic discovery/activation and lifecycle management for `identity-profile.json` (the host activation method is available, but Plugin Manager does not yet expose a selector);
- applying the active profile to every app title, greeting, prompt and wake
  alias at runtime.

Therefore this commit establishes the host-side data contract and storage,
but does not claim that users can already switch personas in the installed APK.
