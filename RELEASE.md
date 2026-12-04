# How to make a release

Use `fix:`, `feat:`, or `BREAKING CHANGE:` in the commit message. Release Please opens a pull request from those commits. `ci:` and `chore:` do not. The pull request updates [VERSION](VERSION), the `MARKETING_VERSION` lines marked `x-release-please-version` in [Celestial.xcodeproj/project.pbxproj](Celestial.xcodeproj/project.pbxproj), and [CHANGELOG.md](CHANGELOG.md). Do not edit those version lines by hand.

Merging that pull request is the release. GitHub Actions builds the universal app, signs it with the Developer ID Application certificate, notarizes it, staples the ticket, and publishes `Celeste.zip` and `release.sigstore.jsonl` on a GitHub release. The tag is the version with no `v` prefix. The download is `https://github.com/fulldecent/celeste/releases/download/<version>/Celeste.zip`.

Finder Get Info shows `CFBundleShortVersionString`. That string is the marketing version plus the GitHub Actions run number, for example `1.0.0 (12)`. `CFBundleVersion` is the plain build number. The About panel is given the marketing version and that build as separate fields, so it prints `Version 1.0.0 (12)` once.

`release.sigstore.jsonl` has two statements for that zip. The first is SLSA Provenance. The second is `urn:version` and its version is the tag. Check a downloaded copy with:

```sh
gh attestation verify ./Celeste.zip -R fulldecent/celeste --bundle ./release.sigstore.jsonl
gh attestation verify ./Celeste.zip -R fulldecent/celeste --bundle ./release.sigstore.jsonl --predicate-type urn:version
```

The notary credential is a team API key with the Developer role. An individual key cannot call `notarytool`, and a team key cannot be limited to one app. The Developer ID certificate is a separate secret. The repository secrets are:

- `APP_STORE_CONNECT_KEY`
- `APP_STORE_CONNECT_KEY_ID`
- `APP_STORE_CONNECT_ISSUER_ID`
- `DEVELOPER_ID_APPLICATION_P12` (base64 of the Developer ID Application `.p12`)
- `DEVELOPER_ID_APPLICATION_P12_PASSWORD`
- `SPARKLE_PRIVATE_KEY` (the EdDSA seed exported from the login keychain account `Celeste`)

The Sparkle private key stays in the login keychain on this Mac. `sign_update` reads it from there for a local zip. The GitHub secret is only the copy the publish job uses. A password manager holds the same secret so a new Mac can import it. The public half is `SUPublicEDKey` in [Info.plist](Info.plist).

Each published zip is an appcast item. `CFBundleVersion` is the plain build number Sparkle compares. Finder still shows the marketing version and that build, for example `1.1.0 (40)`. The feed is `https://github.com/fulldecent/celeste/releases/latest/download/appcast.xml`.

A local build is [scripts/README.md](scripts/README.md).

The template citation is in the [README References](README.md#references).
