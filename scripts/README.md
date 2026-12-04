# Celeste scripts guide

## build.sh

Builds a universal app, signs it with the Developer ID Application certificate, notarizes it, staples the ticket, and writes `Celeste.zip`.

[VERSION](../VERSION) and the start of `CFBundleShortVersionString` must match. The stamp script appends the build number, so `1.0.0` in VERSION and `1.0.0 (12)` in the built app is the expected pair. The script stops when they do not.

### On this machine

1. The Developer ID Application certificate `Developer ID Application: William Entriken (8Q693ZG5RN)` is in the login keychain.
2. Notarization credentials are stored:

   ```sh
   xcrun notarytool store-credentials AC_PASSWORD \
       --apple-id "example@example.com" \
       --team-id "8Q693ZG5RN" \
       --password "app-specific-password"
   ```

```sh
./scripts/build.sh
```

The release is in [RELEASE.md](../RELEASE.md). GitHub Actions uses a team API key instead of this keychain profile. It sets `CELESTE_BUILD_NUMBER` to the workflow run number so Finder Get Info can tell one published build from the next.

## stamp-release-build-number.sh

Xcode runs this after it writes `Info.plist`. Finder's Version field is `CFBundleShortVersionString`, so the script writes the marketing version and the build number into that field. `CFBundleVersion` stays the plain build number, which is what Sparkle compares. The About panel is given the marketing version and that integer as separate fields, so it prints the build once.

A Release build with `CELESTE_BUILD_NUMBER` set uses that number and does not change [BuildNumber.txt](../BuildNumber.txt). A Release build without it advances the file by one. Debug writes the current number and leaves the file alone, so a test run does not burn a number.
