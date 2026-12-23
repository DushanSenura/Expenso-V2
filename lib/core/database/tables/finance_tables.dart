import 'package:drift/drift.dart';

import 'core_tables.dart';

/// Category allocation of a split expense. Sum of splits == transaction amount.
class TransactionSplits extends Table {
  TextColumn get id => text()();
  TextColumn get transactionId =>
      text().references(Transactions, #id, onDelete: KeyAction.cascade)();
  TextColumn get categoryId => text().references(Categories, #id)();
  IntColumn get amountMinor => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Tags extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().unique()();

  /// ARGB colour chosen by the user; null falls back to a stable default.
  IntColumn get colorValue => integer().nullable()();

  /// Archived tags are hidden from suggestions but stay on past transactions.
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class TransactionTags extends Table {
  TextColumn get transactionId =>
      text().references(Transactions, #id, onDelete: KeyAction.cascade)();
  TextColumn get tagId => text().references(Tags, #id)();

  @override
  Set<Column> get primaryKey => {transactionId, tagId};
}

/// In-app notification centre entries. [dedupeKey] is unique, so the same
/// reminder can never be created twice.
class AppNotifications extends Table {
  TextColumn get id => text()();
  TextColumn get dedupeKey => text().unique()();

  /// budget | bill | subscription | fixed_deposit | goal | weekly | recurring | milestone
  TextColumn get kind => text()();
  TextColumn get title => text()();
  TextColumn get body => text()();
  TextColumn get route => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get readAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Append-only record of financial changes.
class AuditLogs extends Table {
  TextColumn get id => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get action => text()();
  TextColumn get detail => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A saved starting point for a frequent transaction (morning coffee, bus
/// fare). Choosing one only pre-fills the entry form; nothing is posted
/// until the user saves.
class TransactionTemplates extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// income | expense
  TextColumn get type => text()();
  IntColumn get amountMinor => integer().nullable()();
  TextColumn get currencyCode => text()();
  TextColumn get accountId => text().nullable().references(Accounts, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get merchant => text().nullable()();
  TextColumn get description => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
