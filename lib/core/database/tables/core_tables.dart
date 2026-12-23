import 'package:drift/drift.dart';

/// Ledger strategy: account balance is DERIVED as
/// openingBalanceMinor + sum(signed transaction effects). No cached balance
/// column exists, so there is a single source of truth.
class Profiles extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get email => text().nullable()();
  TextColumn get avatarPath => text().nullable()();
  TextColumn get country => text().nullable()();
  TextColumn get currencyCode => text().withDefault(const Constant('LKR'))();
  IntColumn get weekStartDay => integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Accounts extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// cash, savings, current, bank, creditCard, digitalWallet, investment, other
  TextColumn get type => text()();
  TextColumn get currencyCode => text()();
  IntColumn get openingBalanceMinor =>
      integer().withDefault(const Constant(0))();
  TextColumn get institution => text().nullable()();
  BoolColumn get isLiability => boolean().withDefault(const Constant(false))();
  BoolColumn get includeInTotals =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// income | expense
  TextColumn get kind => text()();
  IntColumn get colorValue => integer()();
  TextColumn get iconKey => text()();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();

  /// Parent category for a subcategory (null for a top-level category). The
  /// hierarchy is at most two levels deep; the repository enforces that the
  /// parent is top-level, of the same kind and not the category itself.
  TextColumn get parentId => text().nullable().references(Categories, #id)();

  @override
  Set<Column> get primaryKey => {id};
}

/// Merchant / payee directory. Transactions keep their own `merchant` text,
/// which is the link (matched case-insensitively), so deleting or archiving a
/// directory entry can never change or orphan a historical transaction.
class Merchants extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// Suggested category when this merchant is picked on a new transaction.
  TextColumn get defaultCategoryId =>
      text().nullable().references(Categories, #id)();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Transactions extends Table {
  TextColumn get id => text()();

  /// income | expense | transfer
  TextColumn get type => text()();
  IntColumn get amountMinor => integer().check(
    // ignore: recursive_getters
    amountMinor.isBiggerThanValue(0),
  )();
  TextColumn get currencyCode => text()();
  TextColumn get accountId => text().references(Accounts, #id)();
  @ReferenceName('incomingTransfers')
  TextColumn get toAccountId => text().nullable().references(Accounts, #id)();

  /// For cross-currency transfers: amount credited to the destination.
  IntColumn get toAmountMinor => integer().nullable()();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get merchant => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get notes => text().nullable()();

  /// File name (not a path) of an attached receipt image in the app's
  /// receipts folder, so backups and restores stay path-independent.
  TextColumn get receiptFile => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [];
}

class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}
