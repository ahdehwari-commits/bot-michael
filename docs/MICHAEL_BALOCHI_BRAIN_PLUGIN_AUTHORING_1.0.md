# Balochi Brain Plugin Authoring Guide 1.0

Status: plugin-authoring template for the existing Michael host. This is not a
claim that a Balochi model or inference runtime is currently installed.

## Purpose and roles

**Balochi Brain** is the training plugin in which the human user is the teacher
and Michael is the student. It is not Language Coach (where Michael teaches the
human). The plugin contributes a provider with role `training`; the host only
shows the Training selector while this plugin is enabled.

## Existing host infrastructure reused by this plugin

- Signed plugin package verification and publisher-key identity.
- Manifest schema, semantic version and host API compatibility checks.
- Permission-gated command, context, settings and model-provider contributions.
- Stable reverse-domain provider IDs and model IDs.
- Plugin lifecycle and settings storage.
- Model Hub Training selector, shown only for an enabled training contribution.
- Adapter protocol 1.0 and host-owned runtime execution bridge.
- Runtime readiness checks: only an enabled provider with a compatible trusted
  native driver becomes selectable.

No new native model engine is bundled by this template. The sample declares
`balochi.runtime` as a future host runtime, so it remains **installed / waiting
for a compatible runtime**, not ready or executable. The current app does not
contain a Balochi inference driver or a verified Balochi model.

## Template package

The adjacent `examples/plugins/balochi-brain` directory contains:
- `manifest.json`: a sample training-provider contribution and stable settings.
- `main.js`: a minimal synchronous plugin entrypoint.
- `adapters/model_adapter.js`: a protocol 1.0 request adapter.

The publisher and key IDs in this example are placeholders. A real release must
be signed with the publisher's private key and use the corresponding trusted
public key. Never ship a private signing key inside the plugin or APK.

## Training data and workflow requirements

The production plugin should maintain separate, versioned records for:
1. teacher-approved vocabulary and meaning;
2. pronunciation/audio references and dialect labels;
3. example sentences and translations;
4. lesson objectives and learner level;
5. exercises, submitted answers, corrections and review schedule;
6. confidence/provenance for each item (teacher-approved vs. unverified).

The user remains the teacher. New words or corrections must not silently become
trusted knowledge: present them for teacher approval and preserve the source and
revision history. Keep Makrani Balochi distinct from other Balochi varieties.
Support Arabic and Latin scripts as display/transliteration options without
pretending they are interchangeable pronunciations.

The plugin should be offline-first. Model files and lesson packs are imported
locally or through a separately verified, manually approved package. Do not
send lesson content, voice recordings, customer data or user corrections to a
cloud service. If the model/runtime is missing, keep lesson authoring and
teacher-approved dictionary access available where possible, but do not claim
AI-generated answers are working.

## Model selection and readiness

The sample model ID is an internal stable identifier, not a download URL or a
claim that the candidate model has been validated on the Samsung A55. The
candidate previously discussed (`umairjamali/balochi-qwen-2.5-7b-instruct`)
must still pass license, architecture, tokenizer, memory, speed and Makrani
quality checks. A 7B model must not be presented as phone-ready without tests.

When a compatible native runtime is later added to the host, it must:
- identify its engine, supported model formats and execution modes;
- validate model files and checksums before loading;
- report readiness only after a real load/inference smoke test;
- enforce memory/output limits and cancel cleanly;
- expose no raw native runtime handle to plugin JavaScript.

An adapter-only plugin cannot introduce a brand-new JNI/FFI/native engine into an
already-installed app. Adding a new native engine or native dependency still
requires a host app update. A plugin can add a new adapter without an app update
only when the installed host already has a compatible trusted runtime driver.

## Validation checklist before publishing a real plugin

- Replace all sample publisher identity fields and sign the package.
- Confirm host min version/API and permission declarations.
- Validate manifest, adapter path and package checksums.
- Confirm the provider appears in Training only while the plugin is enabled.
- Confirm it remains disabled until a compatible runtime reports ready.
- Test the exact model on target hardware and test Makrani with teacher-reviewed
  prompts, vocabulary and pronunciation references.
- Test disable, upgrade, rollback and uninstall; remove the Training selector
  when the plugin is disabled or removed.
- Verify that no model or training content leaves the device.
