# Release notes — Expenso 2.0.0 (release candidate, not yet released)

## New
* **Database encryption at rest.** Your data file is now encrypted with a
  random key kept in secure storage. Existing data is migrated automatically on
  first start (a safety copy is kept until the next successful start).
* **Receipt photos are encrypted** (AES-256-GCM); existing receipts are converted automatically at the next start.
* **Subcategories.** One level under any category; reports, budgets, filters
  and exports include them.
* Stronger backup encryption (higher key-derivation cost). Old backups still
  restore.
* Warnings before saving unencrypted backups, CSV or PDF files.
* Merchants, tags, activity history, in-app notification centre, data health
  check, screenshot protection (Android).

## Fixed
* Deleting a bill or subscription payment now moves its due date back; undo
  restores it.
* Deleting an income removes its pending savings suggestions.
* Merchant totals no longer mix currencies.
* Text overflow at large font sizes on several screens, the filter sheet's date
  range row, and PIN/lock/onboarding screens on small phones.

## Things to know
* The optional profile picture is not encrypted.
* If the app's secure storage is wiped, the encrypted data cannot be opened;
  restore a backup. Back up regularly.
* Notifications, biometrics and the release build have not been tested on a
  physical device yet.
