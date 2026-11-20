// ignore_for_file: recursive_getters
import 'package:drift/drift.dart';

import 'core_tables.dart';

/// A spending limit. [categoryId] null means an overall budget.
/// daily/weekly/monthly budgets recur; custom budgets use start/end dates.
class BudgetPlans extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get period => text()();
  IntColumn get limitMinor =>
      integer().check(limitMinor.isBiggerThanValue(0))();
  TextColumn get currencyCode => text()();
  DateTimeColumn get startDate => dateTime().nullable()();
  DateTimeColumn get endDate => dateTime().nullable()();
  BoolColumn get alertsEnabled => boolean().withDefault(const Constant(true))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class SavingsGoals extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get targetMinor =>
      integer().check(targetMinor.isBiggerThanValue(0))();
  TextColumn get currencyCode => text()();
  DateTimeColumn get deadline => dateTime().nullable()();

  /// Account the money is earmarked in. Allocations do not move money, so
  /// account balances (and net worth) are unaffected by goal funding.
  TextColumn get accountId => text().nullable().references(Accounts, #id)();
  TextColumn get iconKey => text().withDefault(const Constant('other'))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Signed allocation to a goal: positive = contribution, negative = withdrawal.
class GoalContributions extends Table {
  TextColumn get id => text()();
  TextColumn get goalId => text().references(SavingsGoals, #id)();
  IntColumn get amountMinor => integer()();

  /// manual | automation
  TextColumn get source => text().withDefault(const Constant('manual'))();
  TextColumn get note => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class SavingsRules extends Table {
  TextColumn get id => text()();
  TextColumn get goalId => text().references(SavingsGoals, #id)();

  /// percent_income | fixed_on_income | round_up | monthly_surplus
  TextColumn get type => text()();

  /// Fixed amount (fixed_on_income) or rounding unit (round_up), minor units.
  IntColumn get valueMinor => integer().withDefault(const Constant(0))();

  /// Percentage in basis points (percent_income, monthly_surplus).
  IntColumn get percentBp => integer().withDefault(const Constant(0))();
  TextColumn get incomeCategoryId =>
      text().nullable().references(Categories, #id)();
  BoolColumn get requireApproval =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One rule firing for one source. (ruleId, sourceKey) is unique, which makes
/// automation idempotent: the same source can never allocate twice.
class RuleAllocations extends Table {
  TextColumn get id => text()();
  TextColumn get ruleId => text().references(SavingsRules, #id)();
  TextColumn get goalId => text().references(SavingsGoals, #id)();
  TextColumn get sourceKey => text()();
  IntColumn get amountMinor => integer()();

  /// pending | applied | dismissed
  TextColumn get status => text()();
  TextColumn get contributionId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {ruleId, sourceKey},
  ];
}
