# Repository instructions

This is an offline iOS worktime app. Preserve the current UI, counting rules, JSON compatibility and stored data unless the user requests a feature change.

For installation requests, read `README.md` (including the Agent Install Prompt section) and `install-on-iphone.sh --help`, then use `install-on-iphone.sh`. Use the user's own locally signed-in Apple account. Let the user perform password, 2FA, device unlock, trust and Developer Mode confirmations themselves.

- Keep the existing `.local-install.env` and its stable Team/Bundle/device settings. Never commit it, provisioning profiles, certificates, signed apps, phone archives, or device/debug logs.
- Do not uninstall the app, clear its container, change its identity, or create test punches on the user's device to solve an install issue. A different Bundle ID is a separate installation, not a data migration.
- A simulator build, device build, install and successful launch are distinct results. Report only completed stages. If launch waits for trust, guide the user and resume verification.
- Use the scripts for core/store and installer mock tests. Tests and build outputs belong in `.build/` and are ignored. Do not force-reset a user's checkout.
- Free Personal Team profiles expire after seven days; the user must rebuild/reinstall using the same identity. This repository does not provide a shared signing identity or a permanent public app distribution service.
