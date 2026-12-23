import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../domain/audit_describe.dart';

/// The record an entry points at, if it still exists.
class AuditReference {
  const AuditReference(this.label, this.route);
  final String label;
  final String? route;
}

/// Read-only access to the local activity log. Nothing here writes or deletes.
class AuditRepository {
  AuditRepository(this._db);
  final AppDatabase _db;

  Stream<List<AuditLog>> watch(AuditFilter f, {int limit = 50}) {
    final q = _db.select(_db.auditLogs)
      ..orderBy([
        (l) => OrderingTerm.desc(l.createdAt),
        (l) => OrderingTerm.desc(l.id),
      ])
      ..limit(limit);
    q.where((l) => _where(l, f));
    return q.watch();
  }

  Expression<bool> _where($AuditLogsTable l, AuditFilter f) {
    final c = <Expression<bool>>[];
    final text = f.query.trim();
    if (text.isNotEmpty) {
      // instr() is a literal substring test, so % and _ are not wildcards.
      final lower = text.toLowerCase();
      Expression<bool> has(Expression<String> col, String needle) =>
          FunctionCallExpression<int>('instr', [
            col.lower(),
            Variable.withString(needle),
          ]).isBiggerThanValue(0);
      c.add(
        has(l.entityType, lower) |
            has(l.action, lower) |
            has(l.action, lower.replaceAll(' ', '_')) |
            has(l.detail, lower),
      );
    }
    if (f.groups.isNotEmpty) {
      c.add(l.entityType.isIn({for (final g in f.groups) ...g.entityTypes}));
    }
    if (f.from != null) c.add(l.createdAt.isBiggerOrEqualValue(f.from!));
    if (f.to != null) c.add(l.createdAt.isSmallerOrEqualValue(f.to!));
    return c.isEmpty ? const Constant(true) : c.reduce((a, b) => a & b);
  }

  /// Total entries (for the screen footer).
  Future<int> count() async {
    final c = _db.auditLogs.id.count();
    final row = await (_db.selectOnly(
      _db.auditLogs,
    )..addColumns([c])).getSingle();
    return row.read(c) ?? 0;
  }

  /// Resolves what each entry refers to *now*. Entries whose record was
  /// deleted get no reference.
  Future<Map<String, AuditReference>> referencesFor(List<AuditLog> logs) async {
    final byType = <String, Set<String>>{};
    for (final l in logs) {
      if (l.entityId == auditAppEntity) continue;
      (byType[l.entityType] ??= {}).add(l.entityId);
    }
    final names = <String, String>{}; // "type:id" -> label
    Future<void> load(String type, String table, String expr) async {
      final ids = byType[type];
      if (ids == null || ids.isEmpty) return;
      final marks = List.filled(ids.length, '?').join(',');
      final rows = await _db
          .customSelect(
            'SELECT id, $expr AS label FROM $table WHERE id IN ($marks)',
            variables: [for (final i in ids) Variable.withString(i)],
          )
          .get();
      for (final r in rows) {
        names['$type:${r.read<String>('id')}'] =
            r.read<String?>('label') ?? entityLabel(type);
      }
    }

    // Table and expression names are literals here, never user input.
    await load(
      'transaction',
      'transactions',
      "COALESCE(NULLIF(description, ''), NULLIF(merchant, ''), type)",
    );
    await load('account', 'accounts', 'name');
    await load('budget', 'budget_plans', 'name');
    await load('goal', 'savings_goals', 'name');
    await load('bill', 'bills', 'name');
    await load('subscription', 'subscriptions', 'name');
    await load('recurring_rule', 'recurring_rules', 'name');
    await load('fixed_deposit', 'fixed_deposits', 'institution');
    await load('category', 'categories', 'name');
    await load('merchant', 'merchants', 'name');
    await load('tag', 'tags', 'name');
    await load('savings_rule', 'savings_rules', "'rule'");

    return {
      for (final l in logs)
        if (names['${l.entityType}:${l.entityId}'] != null)
          l.id: AuditReference(
            names['${l.entityType}:${l.entityId}']!,
            routeFor(l.entityType, l.entityId),
          ),
    };
  }
}

final auditRepositoryProvider = Provider(
  (ref) => AuditRepository(ref.watch(appDatabaseProvider)),
);
