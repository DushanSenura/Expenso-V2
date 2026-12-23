# Release candidate assessment — Expenso V2 2.0.0+1

**Classification: Release candidate — external blockers pending.** Feature-complete and well tested in software. It is not release-ready: the keystore, a confirmed application ID, physical-device testing and a proven CI run need the owner or hardware.

## Final acceptance criteria

| Criterion | Status | Evidence |
|---|---|---|
| Existing V1/V2 features preserved | Met | full suite, migration tests v1→v10 |
| Merchants, tags, audit history, notifications, settings complete | Met (software) | feature tests; notification delivery not device-verified |
| No placeholder pages / dead buttons | Met within what was audited | Phase 2 and 9 sweeps |
| `flutter analyze` clean, format clean | Met | Phase 13 |
| Tests pass | Met: 523/523 (80.2% hand-written coverage) | TEST_REPORT.md |
| App flow on Android | Met on **emulator only** | Phase 12 |
| Physical-device testing | **Not met** | no device available |
| Release build signed with a release key | **Not met** | no keystore; builds are refused without one |
| Database encrypted at rest | Met in software; emulator-verified; **not device-verified** | `SECURITY.md`, `test/unit/database_encryption_test.dart` |
| Subcategories | Met | `test/unit/subcategory_test.dart` |
| Windows / other platforms | **Not claimed** | Windows blocked by Developer Mode; iOS/macOS need a Mac |
| CI proven on GitHub | **Not met** | workflow written, never run |
| Nothing committed or published without approval | Met | working tree is uncommitted |

## Owner actions needed before release
1. Create the release keystore and `android/key.properties` (docs/RELEASE.md).
2. Run `flutter doctor --android-licenses`.
3. Confirm the application ID `com.novacoretechs.expenso_v2` (permanent after publishing).
4. Decide whether receipt images should also be encrypted (they are not today).
5. Decide whether applied savings allocations should be reversed when their income is deleted (today they are kept).
6. Test on at least one physical Android phone: notification delivery and reboot rescheduling, biometrics, screenshot protection, release (R8-off) build behaviour, performance on a real dataset.
7. Review the changes, then commit and push yourself or approve me to do so; then confirm the GitHub CI run.
8. Dependency upgrade pass (minor updates available; see COMPLETION_AUDIT.md Phase 13).
9. Store assets and a privacy policy if publishing to Google Play.

## Test and quality summary
523 automated tests (unit, database, encryption, widget, real-database flows, scale 1k–50k rows on plain and encrypted files, accessibility) pass; 80.2% line coverage of hand-written code; 3 integration tests pass on an Android emulator (app flow, notification delivery, database encryption).
