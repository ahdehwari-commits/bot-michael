# Michael Android installation and update foundation

## Release signing

The existing debug workflow is for development only. It must not be used as an in-place update channel because ephemeral CI debug certificates are not a stable release identity.

The dedicated workflow `.github/workflows/build-android-release.yml` builds a universal ARM32 + ARM64 release APK and publishes it as a GitHub Release asset. It requires these repository Actions secrets:

- `MICHAEL_ANDROID_KEYSTORE_BASE64`: Base64-encoded persistent JKS/PKCS12 keystore.
- `MICHAEL_ANDROID_KEYSTORE_PASSWORD`
- `MICHAEL_ANDROID_KEY_ALIAS`
- `MICHAEL_ANDROID_KEY_PASSWORD`

The keystore must be generated once, backed up offline by the project owner, and reused for every release. Never commit the keystore or passwords. If the key is lost, Android cannot install future APKs as updates over installs signed with that key.

## First-install boundary

An installed Michael build signed with a different certificate cannot be updated in place by Android. The first release signed with the new persistent key therefore requires a one-time migration: back up user data, uninstall the old app if Android reports a signing mismatch, and install the new base APK. Future APKs signed with the same key can be installed as normal updates, subject to Android's package/version rules.

The current repository does not contain a release keystore or signing secrets. The workflow intentionally fails closed until the owner adds the four secrets.

## Delta update reality

Android's package installer installs complete APKs or compatible split APK sets; it does not install a binary patch as an APK. A future delta transport may download a patch and reconstruct the exact complete APK locally, but it must have a reliable matching base APK, patch reconstruction code, sufficient free storage, and a verified final APK before invoking Android's installer. Until those conditions are implemented and tested, the supported update payload is the complete universal APK. This avoids claiming that a patch itself can be installed by Android.

## Current implementation status

- Existing plugin package updates are separate from the Android application package.
- Existing Android CI builds a debug APK; that artifact is not a stable release/update channel.
- The signed release workflow is the first prerequisite for a safe in-place app update channel.
- In-app update discovery, download/progress UI, local APK handoff to Android's package installer, rollback/recovery UX, and device-level update tests remain separate implementation tasks.
