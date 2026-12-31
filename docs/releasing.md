# Releasing

Every push to `main` runs the tests and builds the app on GitHub Actions
(`.github/workflows/build.yml`).

If no release exists yet for the version in `Resources/Info.plist`, the same run
publishes one: it tags the commit `v<version>` and attaches `PFGUI.zip`.

To publish a new version:

1. Raise `CFBundleShortVersionString` in `Resources/Info.plist`.
2. Commit and push to `main`.

The release text comes from `docs/release-notes.md`.

The build is signed ad hoc and not notarized. That is why the install instructions
ask people to remove the quarantine flag.
