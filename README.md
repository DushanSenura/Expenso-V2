# Expenso V2

A private, offline-first personal finance app by **NovaCore Techs**, built with
Flutter. Track income and expenses, manage accounts, budgets, savings goals,
bills, subscriptions and fixed deposits, and understand your money with
reports, a forecast and plain-language insights. All data stays on your device.

Design language: Claymorphism for content, Liquid Glass for navigation, sheets
and dialogs, with light and dark themes.

## Highlights

* Accounts (cash, bank, card, wallet, investment), transfers (including
  cross-currency), split transactions, tags, merchants, receipts.
* Budgets with status thresholds and forecasts; savings goals with projections
  and optional automatic savings rules.
* Bills, subscriptions, recurring transactions, fixed deposits, money calendar.
* Reports, net worth, financial-health score, insights, cash-flow forecast,
  weekly reviews.
* In-app notification centre with optional system reminders.
* Encrypted backup and verified restore, CSV and PDF export.
* App lock (PIN, optional biometrics), privacy mode, reduce-motion and
  reduce-transparency settings, screen-reader support, desktop keyboard
  shortcuts.

What is and is not finished is listed honestly in [docs/STATUS.md](docs/STATUS.md).

## Getting started

Requirements: Flutter 3.44 / Dart 3.12 (or newer stable), and the toolchain of
each platform you target.

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # Drift code
flutter run                                                # pick a device
```

On Windows, enable Developer Mode first (`start ms-settings:developers`) so
plugins can create symlinks.

## Quality checks

```bash
dart format .
flutter analyze
flutter test                                   # unit, database, widget, journey tests
flutter test integration_test -d <device id>   # real UI on a device or emulator
```

## Project layout

```text
lib/
  app/            shell, theme, router, bootstrap
  core/           database, money, security, services, errors, utils
  design_system/  clay, glass, motion, shared components
  features/       one folder per feature (data / domain / application / presentation)
test/             unit, repositories, widgets, integration-style journey
integration_test/ device-level UI flow
docs/             architecture, security review, release guide, status
```

More detail: [Architecture](docs/ARCHITECTURE.md),
[Security](docs/SECURITY.md), [Release](docs/RELEASE.md).

## Money correctness in one paragraph

Amounts are integers in a currency's minor unit; currencies are never added
without an explicit conversion; transfers are not income or spending; account
balances are derived from a single ledger rather than stored; and every
multi-step financial change is one database transaction with unique keys that
make reminders, recurring postings and payments safe to repeat.

## Disclaimer

Expenso is a personal tracker, not a bank or an advisor. Estimates, forecasts
and the health score are informational only.
