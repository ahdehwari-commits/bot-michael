# Michael .mdev offline package builder

This tool creates the first supported .mdev format: a signed bundle containing
one Android DEX module. It runs locally and does not upload code or require a
paid account.

## Install

    python -m pip install -r tools/mdev/requirements.txt

## Create a publisher key (once)

Keep this private key offline and backed up securely. Never commit it, put it
inside an app package, or send it with the module.

    openssl genpkey -algorithm ED25519 -out michael-publisher-private.pem
    chmod 600 michael-publisher-private.pem

## Build a package

    python tools/mdev/build_mdev.py \
      --private-key michael-publisher-private.pem \
      --dex path/to/module.dex \
      --output output/my-module.mdev \
      --bundle-id org.example.michael.bundle \
      --version 1.0.0 \
      --publisher-id org.example.michael \
      --publisher-key-id publisher-2026 \
      --module-id org.example.michael.voice \
      --module-version 1.0.0 \
      --entrypoint org.example.michael.voice.EntryPoint

The command prints the matching public key in hexadecimal. Enter that public
key in Michael's package installer. The private key is not included in the
archive. The manifest/checksum bytes and detached Ed25519 signature follow the
format verified by MichaelDevelopmentBundleInstaller.

## Important limitations

- The DEX must be built separately against Michael's native-module contract.
  This builder does not compile Java/Kotlin.
- Only native DEX payloads are currently supported. Flutter .mplugin packages,
  model files, voice assets, and host APK updates are not bundled.
- A module executes inside Michael's Android process with the app's privileges.
  Install only code from a publisher whose key you trust.
- The current installed app needs the one-time host-loader update before it can
  install .mdev packages.
