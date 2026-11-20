# Release guide

## Versioning

`pubspec.yaml` -> `version: <name>+<build>`. The name is shown in About; the
build number must increase with every store upload.

## Before every release

```bash
dart format --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
flutter pub outdated        # review; update deliberately
```

Then run the on-device flow on at least one real phone:

```bash
flutter test integration_test/app_flow_test.dart -d <device id>
```

## Android

Prerequisites: Android SDK (accept licences with `flutter doctor
--android-licenses`), JDK 17.

**Signing.** Release builds are signed with your own upload key, never with the
debug key.

1. Create a keystore once and keep it (and its passwords) safe and out of git:
   `keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`
2. Create `android/key.properties` (git-ignored):

   ```properties
   storePassword=...
   keyPassword=...
   keyAlias=upload
   storeFile=C:/path/to/upload-keystore.jks
   ```

3. `flutter build appbundle --release` (Play Store) or
   `flutter build apk --release`.

If `key.properties` is missing, release builds fall back to the debug key so
`flutter run --release` still works; such a build must not be published.

Notes:

* `minSdk` follows Flutter's default. Code shrinking (R8) is **off**. If you
  turn it on, add keep rules for `flutter_local_notifications` (see the
  plugin's README) and test notifications on a release build.
* `flutter_local_notifications` needs core-library desugaring; it is enabled in
  `android/app/build.gradle.kts`.
* The plugin is pinned to 22.x because 23.x requires Android platform
  `android-37`, which some SDK installs expose as `android-37.0` and Gradle
  cannot resolve. Move to 23.x when your SDK resolves it.

## iOS and macOS

These need a Mac with Xcode; they could not be built in the environment this
project was developed in.

* Set the bundle identifier and team in Xcode (`ios/Runner.xcworkspace`).
* `Info.plist` already has Face ID, camera and photo-library usage strings.
* Enable the Push/Notifications capability is **not** needed (local
  notifications only).
* macOS: the app sandbox entitlement and user-selected-file read/write are set
  for saving backups and exports.
* `flutter build ipa --release` / `flutter build macos --release`.

## Windows and Linux

* Windows: enable Developer Mode (symlink support for plugins), then
  `flutter build windows --release`. Only the build output folder is needed to
  run; an MSIX/installer is not configured.
* Linux: `flutter build linux --release`. System notifications cannot be
  scheduled on Linux; reminders appear in the app.

## Web

Not a supported target for this release. The database layer uses `drift_flutter`
(which has a WebAssembly implementation), but the required `sqlite3.wasm` and
worker assets are not set up and receipts/file saving are not web-ready.

## Release checklist

- [ ] Version bumped
- [ ] Analyze, format and unit/widget tests pass
- [ ] Integration test passes on a physical device
- [ ] Tested upgrade from the previous release (database migration)
- [ ] Release build opens, lock screen works, backup and restore work
- [ ] Notifications permission and a scheduled reminder verified on device
- [ ] Store listing: privacy statement matches `docs/SECURITY.md`
