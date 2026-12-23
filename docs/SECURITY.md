# Security and privacy

Scope: the Expenso V2 source in this repository, reviewed by reading the code
and by tests. There has been **no independent penetration test**, and no
physical-device verification yet. Nothing here claims the app is "completely
secure"; it lists what is protected, against whom, and what is not.

## 1. Threat model

| Threat | Protected? |
|---|---|
| Another app on a stock Android device reading the database | Yes: app sandbox, plus the file is encrypted |
| Someone with the unlocked phone opening the app | PIN or biometrics gate the UI |
| Lost or stolen phone, file extracted (rooted device, forensic tool, developer tooling on a debuggable build) | The database file is encrypted; the key lives in the Android Keystore-backed secure store. Not protected if the attacker can also use the unlocked app or the Keystore on a running, compromised device |
| Malware with root or code running inside the app process | **No** |
| Shoulder surfing, screenshots, app switcher | `FLAG_SECURE` (on by default, can be turned off) and privacy mode. Not verified on a device |
| Receipt photos read from storage | Encrypted (AES-256-GCM, key derived from the database key). The profile picture is not encrypted. The camera/gallery picker's temporary copy is deleted after import on phones |
| Exported CSV/PDF files, unencrypted backups | **No**: they are plain files in a place the user picks. The app warns before saving them |
| Guessing the PIN through the app | Slowed by an escalating lockout and a 100,000-iteration PBKDF2 hash; a 6-digit PIN still has only 10^6 values |
| Clock changes shortening the lockout | **No** (lockout uses the device clock) |
| Rooted or jailbroken device | Not detected, not blocked |

## 2. Architecture

* Data stays on the device. The app makes no network calls and has no
  analytics, ads, crash reporter or cloud sync. Data leaves the device only
  when the user exports or backs up and chooses where to save the file.
* **Database at rest.** SQLite3 Multiple Ciphers (`sqlite3` build hook,
  `source: sqlite3mc`) with its default cipher. The key is applied with
  `PRAGMA key` as raw bytes before any other statement. The app refuses to
  continue if the engine is not the encrypting build, so a stock SQLite can
  never silently store plaintext.
* **Receipts.** Each image is stored as `EXRC1` + 12-byte random nonce + AES-256-GCM ciphertext and tag (`lib/core/services/receipt_cipher.dart`). The key is derived with HKDF-SHA256 from the database key (info `expenso-receipts-v1`), so there is no second secret; losing the database key loses the receipts too. A changed file or wrong key fails authentication. Receipts saved before this change are encrypted in place at the next start (temporary file then rename; safe to interrupt and repeat). Backups carry the decoded image inside the backup file, which has its own optional password encryption, and a restore re-encrypts under the new device's key.
* **PIN.** 6 digits, PBKDF2-HMAC-SHA256 (100,000 iterations, random salt, cost
  stored with the hash, older hashes upgraded on unlock), hashed off the UI
  isolate, compared in constant time, kept in secure storage, never logged.
  The PIN is **not** the database key and changing it never touches the data.
* **Biometrics** (`local_auth`) are optional and the PIN is always the
  fallback. Failures never unlock.
* **Forgotten PIN.** No remote reset. The profile email and a password (stored
  only as a salted PBKDF2 hash) recover it; otherwise the user can erase all
  local data after explicit confirmation. Resetting the PIN does not change the
  database key.

## 3. Key management

* The database key is 32 bytes from `Random.secure()`, hex-encoded, stored
  under `db_key_v1` in `flutter_secure_storage` (Android Keystore-backed
  encryption). It is never derived from the PIN, never hard-coded, never
  written to a log, a backup, an export or the UI.
* **Migration of an existing plaintext database** (in place, automatic on first
  start after upgrading): the key is generated and stored first; the file is
  checkpointed and copied; the copy is encrypted and verified (integrity check,
  foreign-key check, identical row counts for every table, header no longer
  plaintext); the original becomes `.pre-encryption.bak` and the copy takes its
  place; the safety copy is overwritten and deleted on the next successful
  start. Any failure before the swap leaves the original untouched and in use,
  shows a warning, and retries at the next launch. A crash at any step is
  recovered at the next start.
* **Key loss** (secure storage cleared, device restored, app reinstalled with
  the file restored): the data cannot be read. The app shows "Your data cannot
  be opened" and offers *Start fresh* (after confirmation), after which an
  encrypted backup can be restored. There is no key recovery. This is the main
  product risk; backups are the recovery path.
* Overwriting the old plaintext and the safety copy is best effort: flash
  storage may retain old blocks, so deletion cannot be guaranteed.
* On Windows the key is protected by DPAPI, which stops other users but not
  other processes of the same user. Windows is not a release target.

## 4. Backup security

* Versioned JSON. Optional AES-256-GCM with a PBKDF2-HMAC-SHA256 key
  (310,000 iterations for new backups, random salt and nonce, iteration count
  stored in the file, so older 120,000-iteration backups still open).
  Tampering and wrong passwords are detected. Passwords cannot be recovered.
* Backups are independent of the database key, so they restore onto a new
  install. The PIN, its hash, the recovery password and the database key are
  never included.
* The app warns before it writes an unencrypted backup, CSV or PDF.
* Restore validates format, version, table and column names before touching
  data, runs in one transaction, checks foreign keys and row counts, and rolls
  back on failure. Table and column names come from the app's schema, never
  from the file.

## 5. Other controls

| Area | Status |
|---|---|
| SQL injection | User text goes through Drift or bound parameters; interpolated identifiers come from the schema; `LIKE` wildcards are escaped |
| CSV export | Cells starting with `=`, `+`, `-`, `@`, tab or CR get a leading apostrophe |
| Receipts | Random file names, validated (no paths, no `..`) including names read from a backup |
| Logging | No logging of balances, amounts, PINs, keys or personal data; errors shown are plain messages |
| Secrets in source | None; no API keys exist |
| Android auto-backup | Disabled (`allowBackup=false`) |
| Permissions | Biometrics, notifications, boot-completed, plus camera/photos when a receipt or picture is added |
| Audit log | A convenience history, **not tamper-proof**: restoring a backup replaces it and erasing data clears it |
| Clipboard | Not restricted |
| Dependencies | `sqlcipher_flutter_libs` (end-of-life) is not used; the encrypting engine is `sqlite3` 3.5.2 with the maintained sqlite3mc build. Re-run `flutter pub outdated` before each release |

## 6. Known limitations

* The profile picture is not encrypted. Receipts are decrypted in memory to be shown.
* Key loss means data loss unless a backup exists.
* An attacker with root, or code running inside the app, can read data while it
  is unlocked.
* Hardware-backed key storage depends on the device; the app cannot verify it.
* The lockout uses the device clock.
* Exports and unencrypted backups are plain files outside the app's control.
* No independent security test; no physical-device verification yet.

## 7. Evidence

* `test/unit/database_encryption_test.dart` (17 tests, real files, fictional
  data): encryption engine present, new-install key and file, header not
  plaintext and content not visible in the file, migration keeps every row,
  safety copy lifecycle, idempotence, failed verification leaves the original
  untouched, crash after the key was stored, crash mid-swap, crash leaving only
  the safety copy, stale temp file, key lost, wrong key, start fresh, and
  end-to-end through `AppDatabase` (new and migrated).
* `integration_test/database_encryption_test.dart`: passed on the Android
  emulator (Pixel 8 Pro AVD, API 37): the native library is in the APK
  (`libsqlite3mc.so`), a plaintext database migrates, and the app database
  creates and reopens an encrypted file. **Emulator result, not a physical
  device.**
* `integration_test/receipt_encryption_test.dart`: passed on the emulator (legacy receipt converted, new receipt encrypted on app storage, wrong key refused, image displays). Emulator only.
* Backup tests: round trip, wrong password, tampering, legacy iteration count,
  restore rollback. Lock tests: PIN, lockout, forgot-PIN reset.
