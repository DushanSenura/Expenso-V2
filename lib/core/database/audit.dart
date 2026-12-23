import 'package:drift/drift.dart' show Value;

import '../utils/ids.dart';
import 'app_database.dart';

extension AuditLogging on AppDatabase {
  /// Appends an audit record. Call inside the same DB transaction as the
  /// change it describes. [detail] must not contain sensitive free text.
  Future<void> audit(
    String entityType,
    String entityId,
    String action, [
    String? detail,
  ]) async {
    await into(auditLogs).insert(
      AuditLogsCompanion.insert(
        id: newId(),
        entityType: entityType,
        entityId: entityId,
        action: action,
        detail: detail == null ? const Value.absent() : Value(detail),
        createdAt: DateTime.now(),
      ),
    );
  }
}

/// Entity id used for events that are not about one record (app lock, backups).
const auditAppEntity = 'app';

extension AppEventAuditing on AppDatabase {
  /// Records an app-level event (security, backup, reset). Best effort: a
  /// failure to write the audit entry must never block or undo the action it
  /// describes. [detail] must never contain a PIN, password, key or other
  /// secret.
  Future<void> auditEvent(
    String entityType,
    String action, [
    String? detail,
  ]) async {
    try {
      await audit(entityType, auditAppEntity, action, detail);
    } catch (_) {}
  }
}
