// ignore_for_file: recursive_getters
import 'package:drift/drift.dart';

import 'core_tables.dart';

class Subscriptions extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get amountMinor =>
      integer().check(amountMinor.isBiggerThanValue(0))();
  TextColumn get currencyCode => text()();

  /// weekly | monthly | quarterly | yearly | custom
  TextColumn get cycle => text()();
  IntColumn get customDays => integer().nullable()();

  /// Day of month the cycle is anchored to (keeps Jan 31 -> Feb 28 -> Mar 31).
  IntColumn get anchorDay => integer()();
  DateTimeColumn get nextRenewal => dateTime()();
  TextColumn get accountId => text().nullable().references(Accounts, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  IntColumn get reminderDays => integer().withDefault(const Constant(3))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get cancelledAt => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Bills extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get amountMinor =>
      integer().check(amountMinor.isBiggerThanValue(0))();
  TextColumn get currencyCode => text()();

  /// none | weekly | monthly | quarterly | yearly | custom
  TextColumn get recurrence => text()();
  IntColumn get customDays => integer().nullable()();
  IntColumn get anchorDay => integer()();

  /// Next unpaid due date; null once a one-off bill has been paid.
  DateTimeColumn get nextDue => dateTime().nullable()();
  TextColumn get accountId => text().nullable().references(Accounts, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  IntColumn get reminderDays => integer().withDefault(const Constant(3))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One payment of one due date. (kind, obligationId, dueDate) is unique, so
/// the same bill or renewal can never be recorded twice.
class ObligationPayments extends Table {
  TextColumn get id => text()();

  /// bill | subscription
  TextColumn get kind => text()();
  TextColumn get obligationId => text()();
  DateTimeColumn get dueDate => dateTime()();
  IntColumn get amountMinor => integer()();
  TextColumn get currencyCode => text()();

  /// Expense transaction created for this payment, if any.
  TextColumn get transactionId => text().nullable()();
  DateTimeColumn get paidAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {kind, obligationId, dueDate},
  ];
}

class RecurringRules extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// income | expense
  TextColumn get type => text()();
  IntColumn get amountMinor =>
      integer().check(amountMinor.isBiggerThanValue(0))();
  TextColumn get currencyCode => text()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get categoryId => text().references(Categories, #id)();
  TextColumn get merchant => text().nullable()();

  /// daily | weekly | monthly | quarterly | yearly | custom
  TextColumn get frequency => text()();
  IntColumn get customDays => integer().nullable()();
  DateTimeColumn get startDate => dateTime()();
  DateTimeColumn get endDate => dateTime().nullable()();
  DateTimeColumn get nextDue => dateTime()();

  /// true: post automatically; false: ask for confirmation first.
  BoolColumn get autoPost => boolean().withDefault(const Constant(false))();
  BoolColumn get isPaused => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// (ruleId, dueDate) is unique: a due date is handled exactly once.
class RecurringOccurrences extends Table {
  TextColumn get id => text()();
  TextColumn get ruleId => text().references(RecurringRules, #id)();
  DateTimeColumn get dueDate => dateTime()();

  /// posted | pending | skipped
  TextColumn get status => text()();
  TextColumn get transactionId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {ruleId, dueDate},
  ];
}

/// Fixed deposit record. A standalone asset: it does not move money in or
/// out of tracked accounts.
class FixedDeposits extends Table {
  TextColumn get id => text()();
  TextColumn get institution => text()();
  TextColumn get referenceNo => text().nullable()();
  IntColumn get principalMinor =>
      integer().check(principalMinor.isBiggerThanValue(0))();
  TextColumn get currencyCode => text()();

  /// Annual rate in basis points (725 = 7.25%).
  IntColumn get rateBp => integer()();
  DateTimeColumn get startDate => dateTime()();
  DateTimeColumn get maturityDate => dateTime()();

  /// simple | compound
  TextColumn get method => text()();

  /// monthly | quarterly | semiannual | annual (compound only)
  TextColumn get compounding => text().withDefault(const Constant('annual'))();

  /// atMaturity | monthly | quarterly | annual (informational)
  TextColumn get payout => text().withDefault(const Constant('atMaturity'))();
  IntColumn get reminderDays => integer().withDefault(const Constant(7))();

  /// active | closed (matured is derived from the maturity date)
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get closedAt => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
