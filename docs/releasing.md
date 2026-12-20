# Releasing

How a version of this fork is built, signed and published, and how installed copies find it. The
island's design is in [Island Window and Liquid Glass](island.md); data sources are in
[Provider Architecture](providers.md).

## What a Release Is

- A GitHub release on `riverfjs/claude-notch-tracker` tagged `v<version>`, with one app per
  architecture, `ClaudeNotch-arm64.zip` for Apple Silicon and `ClaudeNotch-x86_64.zip` for Intel,
  and three Sparkle feeds. Each app holds only its own architecture, its embedded Sparkle framework
  included (`ditto --arch` thins it), so neither download carries the other's code: 1.9 MB and
  2.0 MB, against 3.5 MB for the one universal zip of 0.5.1.
- `Resources/Info.plist` names the base feed,
  `https://github.com/riverfjs/claude-notch-tracker/releases/latest/download/appcast.xml`, and
  `make-app.sh` rewrites it in each app to `appcast-arm64.xml` or `appcast-x86_64.xml`. Each of
  those lists only its own architecture's zip. Sparkle 2 can mark an update as Apple Silicon only
  (`sparkle:hardwareRequirements` accepts `arm64` and nothing else), so a separate feed is the only
  way to keep Intel copies on Intel builds.
- `appcast.xml` itself serves copies of 0.5.1, the one universal release. It lists the Apple
  Silicon zip first, marked `arm64`, then the Intel zip: an Intel Mac skips the first, and an Apple
  Silicon Mac takes the first of two equal versions.
- GitHub redirects `releases/latest/download/…` to the newest full release (pre-releases are
  skipped), so publishing a release is all it takes to offer an update. Automatic checks are on.
- The fork has its own bundle ID (`io.github.riverfjs.claudenotch`), update feed and Sparkle key.
  It installs beside the original app with separate settings and never takes the original's
  updates. Its settings start fresh: preferences saved by the original are not carried over, and a
  DeepSeek key saved there stays in the Keychain but has to be saved once more from the gear before
  the fork offers DeepSeek.
- `docs/appcast.xml` and `docs/index.html` belong to the original app's website. This fork's
  releases do not use them.

## Keys

- The Sparkle EdDSA private key lives in the login Keychain (Sparkle's `ed25519` account), created
  with Sparkle's `generate_keys`. Its public half is `SUPublicEDKey` in `Resources/Info.plist`.
- Back the private key up with `generate_keys -x <file>` into a password manager. Without it no
  installed copy can accept another update; users would have to download and replace the app by
  hand.
- `sign_update` reads the key from the Keychain (macOS may ask once to allow it), or from the file
  named by `SPARKLE_KEY_FILE`.

## Signing

- With a Developer ID Application identity in the keychain, `make-app.sh` signs with it, and with
  `NOTARY_PROFILE` set it notarizes and staples each app. Such a release needs no install step.
- Thinning breaks the signatures Sparkle ships with, so `make-app.sh` signs the framework inside
  out (the two XPC services, `Autoupdate`, `Updater.app`, the framework, then the app; never
  `--deep`) and checks the result with `codesign --verify --deep --strict`.
- Until then `UNNOTARIZED=1` ships an ad-hoc signed build. Gatekeeper refuses to open it after a
  download, so the README and the release notes give the one command that clears the quarantine
  flag: `xattr -cr "/Applications/Claude Notch.app"`. An ad-hoc signature changes with every
  build, so macOS asks for Keychain access ("Always Allow") again after each update.

## Steps

1. Set the version in `Resources/Info.plist` (`CFBundleShortVersionString` and
   `CFBundleVersion`) and in `AppInfo.version`, commit, tag `v<version>`, and push main and the
   tag.
2. Run `UNNOTARIZED=1 bash scripts/release.sh "One-line release notes"`. Drop `UNNOTARIZED` once a
   Developer ID is set up.

The script stops unless main is clean and pushed, the tag points at HEAD on the remote, both version
numbers match, and each app holds only its own architecture and reads its own feed. It writes the
three feeds into `dist/` and uploads them with both zips; the release notes say which zip suits
which Mac and get the `xattr` step whenever the build is not notarized. For a quick local build of
one app, run `ALLOW_ADHOC=1 ARCHS=arm64 bash scripts/make-app.sh`.
