# Proposal: database encryption at rest

**Status: APPROVED and IMPLEMENTED** (see `SECURITY.md` for the as-built
description). Decisions taken: design as proposed; sqlite3mc via the `sqlite3`
build hook; receipts not encrypted; Windows not a release target. The text
below is the original proposal.

## 1. Problem

The Drift/SQLite file (`expenso_v2.sqlite`, in the app's private storage) is
plaintext. The PIN only gates the UI. Who can read it:

| Attacker | Can read the file today? |
|---|---|
| Another app on a stock, non-rooted Android | No (app sandbox) |
| Someone with the unlocked phone | Not via the app (PIN), but yes via developer tooling on a debuggable build |
| Forensic extraction / rooted device / lost phone without device encryption | **Yes** |
| Android Auto Backup | No (`allowBackup=false`) |
| Windows desktop | **Yes**, any process of the same user can read the file |

Android devices with a screen lock use file-based encryption, which covers the
lost-phone case when the phone is powered off. App-level encryption adds
defence for rooted devices, extraction tools, and desktop.

## 2. Requirements

* The key is **random**, never hard-coded and **never derived from the PIN**
  (the PIN has only 10^6 values; deriving a key from it would be brute-forced
  in seconds, and changing the PIN would force a full re-encrypt).
* Existing users keep all data (in-place migration, with rollback).
* No backend. Works offline.
* The existing encrypted-backup format keeps working and stays independent of
  the database key.
* Drift, the schema (v9) and the repositories do not change.

## 3. Proposed design

1. **Engine.** SQLite3 Multiple Ciphers (`sqlite3mc`) via the `sqlite3`
   package's build hook (`hooks: user_defines: sqlite3: source: sqlite3mc`),
   cipher ChaCha20-Poly1305 or AES-256. This replaces any use of
   `sqlcipher_flutter_libs`: the version in the lock file (0.7.0+eol) is
   end-of-life and is only a transitive dependency; it should not be adopted.
   The exact hook options must be confirmed in a spike before committing to
   this choice.
2. **Key.** 32 random bytes from `Random.secure()`, generated on first
   encrypted start and stored in `flutter_secure_storage` (Android Keystore
   backed; entry name `db_key_v1`). Applied with `PRAGMA key`/`PRAGMA hexkey`
   immediately after opening, before any other statement.
3. **PIN unaffected.** The PIN stays a UI gate. Changing or forgetting it never
   touches the database key. (Optional later: Keystore entry requiring
   biometric authentication; deliberately out of this proposal.)
4. **Migration (existing plaintext databases).**
   1. Detect plaintext (open without key and read `sqlite_master`).
   2. Make a safety copy next to the DB (`.pre-encryption.bak`).
   3. `sqlcipher_export`-style: create the encrypted DB, `ATTACH` it with the
      new key, copy schema and data, verify row counts and
      `PRAGMA integrity_check`/`foreign_key_check`.
   4. Atomically swap files, store the key **before** the swap, then securely
      delete the plaintext original and the safety copy after the next
      successful open.
   5. Any failure leaves the original plaintext DB in use and reports an
      error. The key is written first and the swap last, so a crash at any
      point is recoverable on next start.
5. **Failure modes handled.**
   * Key lost (secure storage cleared, e.g. app reinstall restores the DB
     file but not the Keystore): the DB cannot be opened. The app shows a clear
     screen: "restore from an encrypted backup, or start fresh". This is the
     main product risk; it is why backups remain the recovery path.
   * Key exists but DB is plaintext, or the reverse: both are detected and
     handled by the migration state machine.
6. **Backups** are unchanged: logical export (JSON) with the user's backup
   password. They are the portable, key-independent copy.
7. **Receipts** (image files) are not covered by DB encryption. They could be
   encrypted file-by-file with the same key in a second step; call that out as
   a separate decision.

## 4. Platforms

| Platform | Key storage | Verdict |
|---|---|---|
| Android | Keystore via secure storage | Supported, needs a device test |
| Windows | DPAPI via secure storage (protects against other users, **not** other processes of the same user) | Weaker guarantee; document it |
| iOS / macOS / Linux / web | Not in release scope | Not claimed |

## 5. Cost and risk

* Effort: about 2 days: spike (0.5), migration + failure handling (1), tests
  and docs (0.5).
* Risks: native build changes (Android NDK/CMake on this machine has not been
  verified: the debug build crashed the Gradle daemon in Phase 7, see
  COMPLETION_AUDIT); app size grows by about 1 to 2 MB; slightly slower I/O
  (typically under 10%, to be measured with the 50k-row dataset in Phase 10);
  permanent data loss if the key is lost without a backup.
* Tests: migration of a populated plaintext DB, crash-at-each-step recovery,
  wrong key, missing key, backup/restore across the migration. All with
  fictional data.

## 6. Alternatives considered

| Option | Why not (now) |
|---|---|
| Key derived from PIN | Brute-forceable, couples PIN changes to re-encryption. Rejected. |
| Key hard-coded / in the APK | Trivially extracted. Rejected. |
| Encrypt individual columns | Breaks sorting, searching and SQL aggregates. Rejected. |
| Do nothing, rely on OS file encryption | Acceptable for Android with screen lock; not for desktop or rooted devices. Valid if you prefer simplicity. |

## 7. Decision needed

1. Approve the design as is, approve it with changes, or choose "do nothing
   and document the limitation".
2. Is Windows in release scope? (It decides whether the weaker DPAPI guarantee
   matters.)
3. Should receipts be encrypted too?
