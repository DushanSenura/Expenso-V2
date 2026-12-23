import '../../../core/database/app_database.dart';

/// Filter groups shown in the Activity screen.
enum AuditGroup {
  transactions('Transactions', {'transaction'}),
  accounts('Accounts', {'account'}),
  budgets('Budgets', {'budget'}),
  goals('Savings goals', {'goal', 'savings_rule'}),
  obligations('Bills & subscriptions', {
    'bill',
    'subscription',
    'recurring_rule',
    'fixed_deposit',
  }),
  organisation('Categories, merchants & tags', {'category', 'merchant', 'tag'}),
  backup('Backup & restore', {'backup', 'database'}),
  security('Security', {'security'}),
  settings('Settings', {'profile'});

  const AuditGroup(this.label, this.entityTypes);
  final String label;
  final Set<String> entityTypes;

  static AuditGroup? of(String entityType) {
    for (final g in values) {
      if (g.entityTypes.contains(entityType)) return g;
    }
    return null;
  }
}

const _entityNames = {
  'transaction': 'Transaction',
  'account': 'Account',
  'budget': 'Budget',
  'goal': 'Savings goal',
  'savings_rule': 'Savings rule',
  'bill': 'Bill',
  'subscription': 'Subscription',
  'recurring_rule': 'Recurring transaction',
  'fixed_deposit': 'Fixed deposit',
  'category': 'Category',
  'merchant': 'Merchant',
  'tag': 'Tag',
  'backup': 'Backup',
  'database': 'Database',
  'security': 'Security',
  'profile': 'Profile',
};

String entityLabel(String entityType) =>
    _entityNames[entityType] ??
    (entityType.isEmpty
        ? 'Record'
        : entityType[0].toUpperCase() +
              entityType.substring(1).replaceAll('_', ' '));

const _actions = {
  'create': 'created',
  'update': 'updated',
  'delete': 'deleted',
  'restore': 'restored',
  'archive': 'archived',
  'unarchive': 'restored from archive',
  'rename': 'renamed',
  'merge': 'merged',
  'pay': 'payment recorded',
  'pause': 'paused',
  'resume': 'resumed',
  'cancel': 'cancelled',
  'enable': 'enabled',
  'disable': 'disabled',
  'close': 'closed',
  'reopen': 'reopened',
  'contribute': 'contribution added',
  'withdraw': 'withdrawal made',
  'adjust_opening_balance': 'opening balance adjusted',
  'update_regional': 'regional settings changed',
  // security
  'pin_set': 'PIN set',
  'pin_changed': 'PIN changed',
  'pin_removed': 'PIN removed',
  'pin_reset_via_recovery': 'PIN reset using recovery details',
  'biometrics_enabled': 'biometric unlock turned on',
  'biometrics_disabled': 'biometric unlock turned off',
  'auto_lock_changed': 'auto-lock time changed',
  'unlock_lockout': 'unlock temporarily blocked after wrong PINs',
  'recovery_password_set': 'recovery password set',
  'recovery_password_changed': 'recovery password changed',
  'reset_all_data': 'all data erased',
  // backup
  'restore_failed': 'restore failed (nothing was changed)',
  'clear_financial_data': 'all financial data cleared',
};

/// For example "Transaction deleted" or "PIN changed". Security and backup events read as
/// sentences on their own, others as record name then action.
String describeActivity(AuditLog l) {
  final a = _actions[l.action] ?? l.action.replaceAll('_', ' ');
  final name = _entityNames[l.entityType];
  if (l.entityType == 'security') {
    return a[0].toUpperCase() + a.substring(1);
  }
  if (l.entityType == 'database') {
    return l.action == 'repair' ? 'Database repaired' : 'Database: $a';
  }
  if (l.entityType == 'backup') {
    return switch (l.action) {
      'create' => 'Backup created',
      'restore' => 'Backup restored',
      _ => 'Backup: $a',
    };
  }
  return '${name ?? entityLabel(l.entityType)} $a';
}

/// Where tapping "Open record" goes for an entity that still exists.
String? routeFor(String entityType, String entityId) => switch (entityType) {
  'transaction' => '/transactions/$entityId',
  'account' => '/accounts/$entityId',
  'budget' => '/budgets/$entityId',
  'goal' => '/goals/$entityId',
  'bill' => '/bills/$entityId',
  'subscription' => '/subscriptions/$entityId',
  'fixed_deposit' => '/fixed-deposits/$entityId',
  'merchant' => '/merchants/$entityId',
  'tag' => '/tags/$entityId',
  'recurring_rule' => '/recurring',
  'category' => '/categories',
  _ => null,
};

/// The audit filter used by the Activity screen.
class AuditFilter {
  const AuditFilter({
    this.query = '',
    this.groups = const {},
    this.from,
    this.to,
  });
  final String query;
  final Set<AuditGroup> groups;
  final DateTime? from;

  /// Inclusive (end of the selected day).
  final DateTime? to;

  bool get isEmpty =>
      query.trim().isEmpty && groups.isEmpty && from == null && to == null;

  AuditFilter copyWith({
    String? query,
    Set<AuditGroup>? groups,
    DateTime? from,
    DateTime? to,
    bool clearDates = false,
  }) => AuditFilter(
    query: query ?? this.query,
    groups: groups ?? this.groups,
    from: clearDates ? null : (from ?? this.from),
    to: clearDates ? null : (to ?? this.to),
  );

  @override
  bool operator ==(Object other) =>
      other is AuditFilter &&
      other.query == query &&
      other.from == from &&
      other.to == to &&
      other.groups.length == groups.length &&
      other.groups.containsAll(groups);

  @override
  int get hashCode =>
      Object.hash(query, from, to, Object.hashAllUnordered(groups));
}
