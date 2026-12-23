import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/utils/ids.dart';

class ProfileRepository {
  ProfileRepository(this._db);
  final AppDatabase _db;

  Stream<Profile?> watchProfile() =>
      _db.select(_db.profiles).watch().map((r) => r.isEmpty ? null : r.first);

  /// Creates the single local profile, or updates it if one exists.
  Future<void> save({
    required String name,
    String? email,
    String? avatarPath,
    String? country,
    required String currencyCode,
    required int weekStartDay,
  }) async {
    final now = DateTime.now();
    final existing = await _db.select(_db.profiles).get();
    if (existing.isEmpty) {
      await _db
          .into(_db.profiles)
          .insert(
            ProfilesCompanion.insert(
              id: newId(),
              name: name,
              email: Value(email),
              avatarPath: Value(avatarPath),
              country: Value(country),
              currencyCode: Value(currencyCode),
              weekStartDay: Value(weekStartDay),
              createdAt: now,
              updatedAt: now,
            ),
          );
    } else {
      final before = existing.first;
      await (_db.update(
        _db.profiles,
      )..where((p) => p.id.equals(existing.first.id))).write(
        ProfilesCompanion(
          name: Value(name),
          email: Value(email),
          avatarPath: Value(avatarPath),
          country: Value(country),
          currencyCode: Value(currencyCode),
          weekStartDay: Value(weekStartDay),
          updatedAt: Value(now),
        ),
      );
      // Only regional settings are logged, never name, email or avatar.
      final changes = [
        if (before.currencyCode != currencyCode)
          'primary currency ${before.currencyCode} -> $currencyCode',
        if (before.weekStartDay != weekStartDay)
          'week start ${before.weekStartDay} -> $weekStartDay',
      ];
      if (changes.isNotEmpty) {
        await _db.audit(
          'profile',
          before.id,
          'update_regional',
          changes.join('; '),
        );
      }
    }
  }
}

final profileRepositoryProvider = Provider(
  (ref) => ProfileRepository(ref.watch(appDatabaseProvider)),
);

final profileProvider = StreamProvider<Profile?>(
  (ref) => ref.watch(profileRepositoryProvider).watchProfile(),
);
