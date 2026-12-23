# Architecture

Expenso V2 is an offline-first Flutter app. Everything lives in a local SQLite
database; there is no backend.

## Layers

Each feature under `lib/features/<feature>/` follows the same shape:

| Layer | Folder | Contents |
|---|---|---|
| Presentation | `presentation/` | Screens, widgets, dialogs. No SQL, no money maths. |
| Application | `application/` | Riverpod providers and controllers (state, settings). |
| Domain | `domain/` | Pure Dart: entities, calculations, rules. No Flutter, no database. |
| Data | `data/` | Repositories and services over Drift. |

Shared code:

* `lib/core/` – database, money, security helpers, services (receipts, file
  I/O), errors, utilities.
* `lib/design_system/` – clay and glass components, motion tokens, reusable
  widgets. Feature screens take colours, spacing and motion from here.
* `lib/app/` – app shell, theme, router, bootstrap.

Pure logic in `domain/` is what the unit tests exercise most heavily
(calculations, recurrence, forecasting, insights, health score, planners).

## Data

* **Drift + SQLite**, schema version 10 (see `lib/core/database/app_database.dart`
  for the migration steps; v10 adds `categories.parent_id` for one level of
  subcategories). `PRAGMA foreign_keys = ON` is set on every open.
* **Encryption at rest.** The file is opened through SQLite3 Multiple Ciphers
  (`sqlite3` build hook). `lib/core/database/database_connection.dart` decides
  once per run whether the file is new, encrypted or plaintext to migrate
  (`database_encryption.dart`); the key lives only in `flutter_secure_storage`.
  `lib/app/database_recovery_app.dart` is shown if the key is lost. Details
  and limits: `SECURITY.md`.
* **Money** is stored as integer minor units with a currency code
  (`lib/core/money/money.dart`). There is no floating point in stored or
  summed amounts. Floating point appears only in display-only chart values and
  in *estimates* (fixed-deposit interest, forecasts), which are rounded back to
  whole minor units and labelled as estimates.
* **Ledger strategy:** an account has an opening balance and no cached
  balance. Balance = opening + income - expenses - transfers out + transfers in
  (credited amount), computed in SQL. There is one source of truth.
* **Transfers** are one row with `account_id`, `to_account_id` and, for
  cross-currency transfers, the amount received. They never count as income or
  spending.
* **Atomicity:** every multi-row financial operation runs in a database
  transaction (create/edit/delete transaction with splits and tags, bill and
  subscription payments, recurring posting, restore).
* **Idempotency** is enforced by unique keys, not by hoping a job runs once:
  `(rule, due date)` for recurring postings, `(kind, id, due date)` for bill
  and renewal payments, `(rule, source)` for savings-rule allocations, and a
  unique key on notification entries.
* **Audit log:** financial changes append to `audit_logs`.
* **Savings goals** are *allocations* (earmarks) inside an account, not
  transfers. They never change account balances or net worth.

## State and navigation

* **Riverpod** for state. Streams from Drift feed `StreamProvider`s; widgets
  `ref.watch` them. Settings kept in `SharedPreferences` are exposed through
  small notifiers.
* **GoRouter** with a `StatefulShellRoute` for the five tabs and top-level
  routes for pushed screens. A pure `launchRedirect` function decides
  splash -> onboarding -> profile -> (lock) -> home and is unit tested.

## Background-ish work

The app does not run in the background. At launch (and on resume) it:

1. reconciles savings rules and recurring transactions (posting anything due
   while it was closed, idempotently),
2. removes receipt files no transaction refers to,
3. syncs the in-app notification centre and (re)schedules OS notifications.

## Security boundaries

See [SECURITY.md](SECURITY.md).
