# Release candidate assessment — Expenso V2 2.0.0+1

**Verdict: feature-complete and well tested in software, but NOT release-ready.** Four items below need the owner and cannot be completed from the codebase.

## Final acceptance criteria

| Criterion | Status | Evidence |
|---|---|---|
| Existing V1/V2 features preserved | Met | full suite, migration tests v1→v9 |
| Merchants, tags, audit history, notifications, settings complete | Met (software) | feature tests; notification delivery not device-verified |
| No placeholder pages / dead buttons | Met within what was audited | Phase 2 and 9 sweeps |
| `flutter analyze` clean, format clean | Met | Phase 13 |
| Tests pass | Met: 436/436 | Phase 13 |
| App flow on Android | Met on **emulator only** | Phase 12 |
| Physical-device testing | **Not met** | no device available |
| Release build signed with a release key | **Not met** | no keystore; builds are refused without one |
| Database encrypted at rest | **Not met / undecided** | `DB_ENCRYPTION_PROPOSAL.md` awaits a decision |
| Windows / other platforms | **Not claimed** | Windows blocked by Developer Mode; iOS/macOS need a Mac |
| CI proven on GitHub | **Not met** | workflow written, never run |
| Nothing committed or published without approval | Met | working tree is uncommitted |

## Owner actions needed before release
1. Create the release keystore and `android/key.properties` (docs/RELEASE.md).
2. Run `flutter doctor --android-licenses`.
3. Confirm the application ID `com.novacoretechs.expenso_v2` (permanent after publishing).
4. Decide on database encryption at rest (and receipt encryption).
5. Decide whether Windows is in scope (needs Developer Mode to test) and whether subcategories are wanted (schema migration).
6. Test on at least one physical Android phone: notification delivery and reboot rescheduling, biometrics, screenshot protection, release (R8-off) build behaviour, performance on a real dataset.
7. Review the changes, then commit and push yourself or approve me to do so; then confirm the GitHub CI run.
8. Dependency upgrade pass (minor updates available; see COMPLETION_AUDIT.md Phase 13).
9. Store assets and a privacy policy if publishing to Google Play.

## Test and quality summary
436 automated tests (unit, database, widget, real-database flows, scale 1k–50k rows, accessibility) pass; about 66% line coverage of hand-written code; 1 integration test passes on an Android emulator.
