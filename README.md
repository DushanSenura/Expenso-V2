<div align="center">

<img src="assets/images/logo.png" alt="Expenso V2 by NovaCore Techs" width="360">

# Expenso V2

**A private, offline-first personal finance app built with Flutter.**

Track money, plan budgets and goals, and understand your finances, with all data kept on your device.

![Version](https://img.shields.io/badge/version-2.0.0%2B1-2563EB)
![Flutter](https://img.shields.io/badge/Flutter-3.44-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.12-0175C2?logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/verified%20on-Android-3DDC84?logo=android&logoColor=white)
![Status](https://img.shields.io/badge/status-in%20development-F59E0B)
![CI](https://github.com/DushanSenura/Expenso-V2/actions/workflows/ci.yml/badge.svg)
![License](https://img.shields.io/badge/license-proprietary-lightgrey)

[Issues](https://github.com/DushanSenura/Expenso-V2/issues) ·
[Architecture](docs/ARCHITECTURE.md) ·
[Security](docs/SECURITY.md) ·
[Release guide](docs/RELEASE.md) ·
[Implementation status](docs/STATUS.md)

</div>

---

## Table of contents

- [Overview](#-overview)
- [Screenshots](#-screenshots)
- [Features](#-features)
- [Technology stack](#-technology-stack)
- [Architecture](#-architecture)
- [Getting started](#-getting-started)
- [Running, testing and quality checks](#-running-testing-and-quality-checks)
- [Project structure](#-project-structure)
- [Using the app](#-using-the-app)
- [Database](#-database)
- [Security and privacy](#-security-and-privacy)
- [Performance](#-performance)
- [Building a release](#-building-a-release)
- [Platform support](#-platform-support)
- [Known limitations](#-known-limitations)
- [Contributing](#-contributing)
- [License](#-license)
- [Author](#-author)

## 📖 Overview

Expenso V2 is a personal finance tracker by **NovaCore Techs**. It is for people who want to record income and spending, keep an eye on budgets, savings goals, bills and subscriptions, and see where their money is going, without creating an online account or sending financial data to a server.

Everything is stored in a local SQLite database. The app has no backend, no analytics and no cloud sync. Data leaves the device only when you export or back it up and choose where to save the file.

**Design language:** Claymorphism for content surfaces and Liquid Glass for navigation, sheets and dialogs, with light and dark themes.

> [!NOTE]
> Expenso is a personal tracker, not a bank or a financial advisor. Estimates, forecasts and the health score are informational only.

## 📸 Screenshots

Captured from the app running on an Android emulator, using made-up sample data (a demo profile, one account and a few transactions).

| Home (light) | Home (dark) | Transactions | Budgets |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/home-light.png" alt="Home dashboard in the light theme showing balance, income, expenses and shortcuts" width="190"> | <img src="docs/screenshots/home-dark.png" alt="Home dashboard in the dark theme" width="190"> | <img src="docs/screenshots/transactions.png" alt="Transaction list with search and category icons" width="190"> | <img src="docs/screenshots/budgets.png" alt="Budgets screen with an overall monthly budget at 50 percent" width="190"> |

| Savings goals | Goal detail | Reports | Quick actions |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/goals.png" alt="Savings goals list with one goal at 40 percent" width="190"> | <img src="docs/screenshots/goal-detail.png" alt="Savings goal detail with progress outlook and milestones" width="190"> | <img src="docs/screenshots/reports.png" alt="Reports overview with cash flow and budget performance" width="190"> | <img src="docs/screenshots/quick-actions.png" alt="Quick actions sheet over the dashboard" width="190"> |

| Onboarding | More (light) | More (dark) |
|:---:|:---:|:---:|
| <img src="docs/screenshots/onboarding.png" alt="First-run introduction screen" width="190"> | <img src="docs/screenshots/more-light.png" alt="More page with appearance settings and links" width="190"> | <img src="docs/screenshots/more-dark.png" alt="More page in the dark theme" width="190"> |

Not yet captured: tablet and desktop layouts, the money calendar, and the backup and restore screen.

## ✨ Features

Everything below is implemented in the source. Gaps are listed in [Known limitations](#-known-limitations) and, in more detail, in [docs/STATUS.md](docs/STATUS.md).

### Money tracking

- **Accounts:** cash, bank, card, wallet and investment accounts, with opening balances and an option to exclude an account from totals. Balances are derived from the ledger, never stored.
- **Transactions:** income, expense and transfer, with categories, merchants, notes, tags, split transactions, receipt photos and search and filters.
- **Merchants and tags:** a merchant directory (spend, history, archive) and a tag manager (colour, rename, merge, archive, any/all filtering).
- **Activity history:** a read-only audit log of changes, with search and filters. It never shows secrets, and it is a convenience record, not tamper-proof.
- **Transfers:** including cross-currency transfers. A transfer is never counted as income or spending.
- **Quick entries:** save a frequent transaction as a template and pre-fill the form from it.
- **Currencies:** LKR, USD, EUR, GBP, INR and JPY. Amounts in different currencies are never added together without an explicit conversion.

### Planning

- **Budgets** with status thresholds (caution and critical) and progress tracking.
- **Savings goals** that earmark money inside an account (they do not move money), with projections and optional automatic savings rules.
- **Recurring transactions**, **subscriptions** and **bills**, with due dates, payments and renewals.
- **Fixed deposits** with an interest calculator.
- **Money calendar** showing what is due and when.

### Insight

- Dashboard with balance, monthly income and spending, cash flow, spending breakdown, upcoming items and recent transactions. Sections can be shown, hidden and reordered.
- Reports, net worth, a financial-health score, plain-language insights, a cash-flow forecast and weekly reviews.

### Data safety

- **Backup and restore:** versioned JSON backups with optional AES-256-GCM password encryption. Restore is validated, runs in one database transaction and rolls back on failure.
- **Export** to CSV and PDF.
- **App lock** with a 6-digit PIN and optional biometrics, plus a privacy mode that hides balances.
- **Forgotten PIN:** reset with the email and password chosen at profile setup, or erase all local data.

### Experience and accessibility

- Light, dark and system themes; reduce-motion and reduce-transparency settings; a date-format preference (device, day first, month first, ISO).
- Adaptive layouts (bottom bar on phones, rail on tablets, sidebar on desktop) and desktop keyboard shortcuts (for example `Ctrl+Shift+N` for quick actions, `Ctrl+1` to `Ctrl+5` for tabs).
- Screen-reader labels, contrast and tap-target checks, and text scaling tested up to 2x.
- Notification centre with optional system reminders (local notifications only). Tapping one opens the specific bill, subscription, deposit, goal or budget.
- Data health check with safe, audited repairs; Android screenshot and app-switcher protection (on by default).

## 🧰 Technology stack

| Area | Technology | Role |
|---|---|---|
| Framework | Flutter 3.44 / Dart 3.12 | Cross-platform UI |
| State management | `flutter_riverpod` 3 | Providers, streams, settings notifiers |
| Navigation | `go_router` 18 | Stateful shell with five tabs, redirects for launch flow |
| Database | `drift` + SQLite (`drift_flutter`) | Local persistence, migrations, SQL-derived balances |
| Charts | `fl_chart` | Dashboard and report charts |
| Security | `flutter_secure_storage`, `local_auth`, `crypto`, `cryptography` | PIN and credential hashes, biometrics, backup encryption |
| Files and media | `file_picker`, `image_picker`, `path_provider` | Backups, exports, receipts, profile picture |
| Export | `pdf`, `printing` | PDF reports |
| Notifications | `flutter_local_notifications`, `timezone`, `flutter_timezone` | Local reminders |
| Utilities | `intl`, `shared_preferences`, `package_info_plus` | Formatting, settings, version info |
| Tooling | `build_runner`, `drift_dev`, `flutter_lints`, `flutter_launcher_icons` | Code generation, linting, icons |
| Testing | `flutter_test`, `integration_test`, `sqlite3`, `leak_tracker_flutter_testing` | Unit, widget, journey and device tests, leak tracking |

## 🏗 Architecture

Offline-first, no backend. Each feature follows the same four layers, described in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

```mermaid
flowchart LR
    UI["Presentation<br/>screens and widgets"] --> APP["Application<br/>Riverpod providers"]
    APP --> DOM["Domain<br/>pure Dart rules and calculations"]
    APP --> DATA["Data<br/>repositories and services"]
    DATA --> DB[("SQLite via Drift")]
    DATA --> SEC["Secure storage<br/>PIN and credential hashes"]
    DATA --> FILES["Files<br/>receipts, backups, exports"]
    UI --> DS["Design system<br/>clay, glass, motion"]
```

Key design rules:

- **Money** is an integer in a currency's minor unit plus a currency code. No floating point in stored amounts.
- **One source of truth:** account balance = opening balance + income - expenses - transfers out + transfers in, computed in SQL.
- **Atomic and idempotent:** multi-row operations run in one database transaction, and unique keys make recurring postings, bill payments and reminders safe to repeat.
- **Launch flow:** a pure, unit-tested `launchRedirect` decides splash, onboarding, profile, lock and home.
- **No background service:** at launch and on resume the app posts due recurring items, cleans orphaned receipt files and syncs notifications.

## 🚀 Getting started

### Prerequisites

- Flutter **3.44** stable (Dart **3.12**; `pubspec.yaml` requires `sdk: ^3.12.1`)
- For Android: Android SDK and JDK 17 (run `flutter doctor --android-licenses`)
- For iOS and macOS: a Mac with Xcode. These targets exist in the repository but have not been built or run (see [Platform support](#-platform-support)).
- On Windows, enabling **Developer Mode** (`start ms-settings:developers`) is required for plugin symlinks.

No environment variables, API keys or external services are needed.

### Install and run

```bash
git clone https://github.com/DushanSenura/Expenso-V2.git
cd Expenso-V2
flutter pub get
flutter run            # choose a connected device or emulator
```

The Drift generated file (`lib/core/database/app_database.g.dart`) is committed. Regenerate it only after changing a table definition:

```bash
dart run build_runner build --delete-conflicting-outputs
```

## 🧪 Running, testing and quality checks

| Task | Command |
|---|---|
| Format | `dart format lib test integration_test` |
| Static analysis | `flutter analyze` |
| Unit, database, widget and journey tests | `flutter test` |
| Device UI flow | `flutter test integration_test/app_flow_test.dart -d <device id>` |
| Coverage | `flutter test --coverage` |
| Regenerate launcher icons | `dart run flutter_launcher_icons` |

The test suite covers money and ledger rules, repositories on an in-memory database, schema migrations from version 1 to 10, real-database widget flows for transactions, accounts, budgets, goals and reports, database integrity and 1,000 to 50,000 row scale tests, backup and restore, export, calculations (budgets, forecast, insights), PIN and credential services, launch redirects, accessibility guidelines and text scaling, and an end-to-end service journey. Widget tests run with leak tracking enabled. At the time of writing `flutter analyze` is clean and 436 tests pass, with about 66% line coverage of hand-written code. The app-flow integration test passes on an Android emulator. It has not been run on a physical device or on Windows. A GitHub Actions workflow (`.github/workflows/ci.yml`) runs format, analysis, tests with coverage, a secret-file guard and a debug APK build; it has not been run on GitHub yet, so its first result is unverified.

## 📁 Project structure

```text
lib/
  app/             app shell, theme, router, bootstrap
  core/            database (Drift), money, security, services, errors, utils
  design_system/   clay, glass, motion and shared components
  features/        one folder per feature, each with data / domain /
                   application / presentation:
                   accounts, analytics, authentication, backup, bills, budgets,
                   categories, dashboard, export, financial_insights,
                   fixed_deposits, money_calendar, more, notifications,
                   onboarding, profile, recurring_transactions, reports,
                   savings_automation, savings_goals, settings, shell, splash,
                   subscriptions, transactions
test/              unit, widgets, helpers and an end-to-end journey test
integration_test/  device-level UI flow
assets/images/     logo, app icon and derived launcher-icon artwork
docs/              architecture, security, release guide, status
android/ ios/ macos/ windows/ linux/ web/   platform projects
```

## 🧭 Using the app

1. **First launch:** an introduction, then profile setup (name, email, password, country, primary currency, week start). The email and password are used only to reset a forgotten PIN.
2. **Add an account** from Accounts (More tab). You need one before recording a transaction.
3. **Record transactions** with the Home shortcuts or the quick-actions button. Use **More** on Home for transfers, bills, subscriptions, budgets and goals.
4. **Plan:** set up budgets, goals, recurring items, bills, subscriptions and fixed deposits.
5. **Review:** Reports and insights, the forecast and weekly review.
6. **Protect:** More, then Security to set a PIN and optional biometrics.
7. **Back up:** More, then Backup and restore. Use a password to encrypt the backup file; passwords cannot be recovered.

## 🗄 Database

Drift on SQLite, schema version **10**, with `PRAGMA foreign_keys = ON` and indexes on the main transaction lookups. Migration steps are in `lib/core/database/app_database.dart` and are tested from every earlier version.

Main tables: `profiles`, `accounts`, `categories`, `merchants`, `transactions`, `transaction_splits`, `tags`, `transaction_tags`, `budget_plans`, `savings_goals`, `goal_contributions`, `savings_rules`, `rule_allocations`, `subscriptions`, `bills`, `obligation_payments`, `recurring_rules`, `recurring_occurrences`, `fixed_deposits`, `app_notifications`, `transaction_templates`, `audit_logs`, `app_settings`.

```mermaid
erDiagram
    ACCOUNTS ||--o{ TRANSACTIONS : "account_id"
    ACCOUNTS ||--o{ TRANSACTIONS : "to_account_id (transfers)"
    CATEGORIES ||--o{ TRANSACTIONS : categorises
    TRANSACTIONS ||--o{ TRANSACTION_SPLITS : "split into"
    CATEGORIES ||--o{ TRANSACTION_SPLITS : categorises
    TRANSACTIONS ||--o{ TRANSACTION_TAGS : tagged
    TAGS ||--o{ TRANSACTION_TAGS : labels
    CATEGORIES ||--o{ BUDGET_PLANS : "budget for"
    SAVINGS_GOALS ||--o{ GOAL_CONTRIBUTIONS : receives
    SAVINGS_GOALS ||--o{ SAVINGS_RULES : "fed by"
    SAVINGS_RULES ||--o{ RULE_ALLOCATIONS : produces
    RECURRING_RULES ||--o{ RECURRING_OCCURRENCES : posts
    ACCOUNTS ||--o{ RECURRING_RULES : uses
    ACCOUNTS ||--o{ BILLS : "paid from"
    ACCOUNTS ||--o{ SUBSCRIPTIONS : "paid from"
```

Restore runs in a single transaction and verifies foreign keys and row counts before committing.

## 🔐 Security and privacy

Summary of what the code does (full review and limits in [docs/SECURITY.md](docs/SECURITY.md)):

- No network calls, analytics, ads or cloud sync. The app makes no network calls. Its own Android manifest requests biometric, notification and boot-completed permissions only; the debug build additionally carries the standard `INTERNET` permission, and the merged release manifest has not been inspected because no release build has been made yet.
- The PIN and the recovery password are never stored; only salted PBKDF2-HMAC-SHA256 hashes in platform secure storage, with an escalating lockout after repeated failures.
- Backups can be encrypted with AES-256-GCM (PBKDF2 key). The PIN, its hash and the password are never included in a backup.
- CSV export neutralises spreadsheet formula injection; receipt file names are validated; SQL uses Drift or bound parameters.
- Android auto-backup is disabled.

> [!IMPORTANT]
> The database file is encrypted at rest (SQLite3 Multiple Ciphers, random 256-bit key in the platform secure store, never derived from the PIN). The PIN only gates the interface. Receipt images are encrypted too (AES-256-GCM, key derived from the database key), but exports and unencrypted backups are plain files you choose where to save. This reduces risk; it does not make the app or device "completely secure". See [docs/SECURITY.md](docs/SECURITY.md). There has been no independent penetration test.

## ⚡ Performance

`test/unit/performance_test.dart` seeds 20,000 transactions and checks query timings and index use (`EXPLAIN QUERY PLAN`). On the development machine it measured roughly 18 ms for balances, under 10 ms for a page of transactions or a text search, about 270 ms for year bucketing and about 410 ms for a full export fetch. These are test-machine figures, not device benchmarks.

## 📦 Building a release

```bash
flutter build apk --release           # Android APK
flutter build appbundle --release     # Android App Bundle (Play Store)
```

Release builds are signed with the key described in `android/key.properties` (git-ignored). Without it the release build is **refused**; it never falls back to the debug key. Full steps, including iOS and macOS notes, are in [docs/RELEASE.md](docs/RELEASE.md). There is no hosted demo, store listing or release pipeline for this project; CI only runs checks.

## 🖥 Platform support

| Platform | State |
|---|---|
| Android | Debug APK builds; the integration test passes on an emulator. Release build not yet made (needs your keystore); no physical-device test |
| iOS, macOS | Project files and icons exist; **not built or run** (needs a Mac) |
| Windows, Linux | Project files exist; **not built or run** |
| Web | Not supported (SQLite, secure storage and file plugins) |

## 🚧 Known limitations

Full list in [docs/STATUS.md](docs/STATUS.md). The main ones:

- If the database key is lost (secure storage cleared) the data cannot be read; restore an encrypted backup. Encryption is verified on the Android emulator, not yet on a physical device.
- Reduce-transparency only swaps glass for solid surfaces.
- Notification delivery, reboot rescheduling and biometrics are not verified on a physical device.
- Categories have no subcategories.
- Desktop panels are not resizable and there is no master-detail layout.
- `flutter_local_notifications` is pinned to 22.x because 23.x needs an Android platform the author's SDK could not resolve.
- No release keystore is included; you must create your own before publishing (see docs/RELEASE.md).

## 🤝 Contributing

There is no `CONTRIBUTING.md` or code of conduct yet. If you want to propose a change, please open an [issue](https://github.com/DushanSenura/Expenso-V2/issues) first. For local development:

1. Create a branch from the default branch.
2. Make your change, keeping money logic in `domain/` and out of widgets.
3. Run `dart format lib test integration_test`, `flutter analyze` and `flutter test`.
4. Commit with a clear message and open a pull request.

## 📄 License

Proprietary, all rights reserved by NovaCore Techs. See [LICENSE](LICENSE). The code is not open source; third-party packages keep their own licences.

## 👤 Author

Developed by **NovaCore Techs**. Repository owner: [DushanSenura](https://github.com/DushanSenura).

Built with the open-source Flutter ecosystem; see `pubspec.yaml` for the full dependency list and `showLicensePage` in the app's About screen for each package's licence.
