# Expenso V2 — Completion roadmap

Derived from `COMPLETION_AUDIT.md`. Each phase starts only after explicit approval.
Effort is a rough estimate of focused work, excluding waiting on devices or approvals.

| Phase | Scope | Findings addressed | Est. effort | Depends on |
|---|---|---|---|---|
| 2 | Feature verification: root-cause and fix D-1; add tests for edit/delete/transfer balance consistency, filters, categories | D-1, D-15 | 1–2 days | — |
| 3 | Merchant management (directory derived from existing text first; additive migration if a table is justified) | D-3 | 2–3 days | Phase 2 |
| 4 | Tag manager (colour, merge, archive, multi-tag filter), additive migration | D-4 | 1–2 days | Phase 3 (shared migration) |
| 5 | Read-only audit history viewer; verify event coverage | D-5 | 1–2 days | — |
| 6 | Notification routing: pending route after unlock, cold start, missing-record guard, read state | D-2 | 2 days + device check | emulator |
| 7 | Security: **encryption proposal first**, then approved implementation; PIN hash upgrade; screenshot protection; backup failure tests | S-1…S-4 | 1 day proposal; 3–5 days implementation | your approval |
| 8 | Date format preference; improved reduced-transparency | D-6, D-7 | 1–2 days | — |
| 9 | Shared error/empty/retry components, layout audit on compact/large/tablet/desktop | D-8, D-9 | 3–4 days | scope decision |
| 10 | DB integrity review, migration tests v1→current, 1k–50k benchmarks, memory | — | 2 days | — |
| 11 | Missing unit/widget tests, expand integration journeys, run on emulator | D-15 | 3–4 days | emulator |
| 12 | Android release: keystore, signing guard, lintVital root cause, APK/AAB, upgrade install test | D-10…D-12 | 1–2 days | **keystore from you** |
| 13 | CI: build job, outdated/audit checks, cleanup review | D-13, D-14 | 1 day | — |
| 14 | Documentation, real screenshots, changelog, release candidate | — | 1–2 days | all above |

**Total: roughly 4–5 working weeks** at one engineer, dominated by phases 7, 9 and 11. Estimates carry wide error until D-1 and the encryption design are understood.

## Recommended order

2 → 5 → 3/4 → 6 → 7 → 8 → 10 → 9 → 11 → 12 → 13 → 14. (5 is cheap and de-risks later audit-trail needs; 7 should be decided before 10 so migration tests cover encryption.)

## External blockers

- Release keystore and passwords (yours to create and keep out of git).
- Accepted Android SDK licences and an emulator/physical device for device-level tests.
- macOS/Xcode for iOS and macOS; Linux host for Linux build.
- Remote CI run requires pushing, which needs your approval.
