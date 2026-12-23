import 'package:drift/native.dart';
import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/integrity.dart';
import 'package:expenso_v2/features/backup/presentation/data_health_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake extends DatabaseIntegrity {
  _Fake(this.report, {this.failCheck = false})
    : super(AppDatabase.forTesting(NativeDatabase.memory()));
  IntegrityReport report;
  bool failCheck;
  int repairs = 0;

  @override
  Future<IntegrityReport> check() async {
    if (failCheck) throw StateError('boom');
    return report;
  }

  @override
  Future<int> repair() async {
    repairs++;
    report = IntegrityReport(const [], checkedAt: DateTime(2026, 3, 10));
    return 2;
  }
}

void main() {
  final when = DateTime(2026, 3, 10, 9);
  Future<_Fake> pump(WidgetTester tester, _Fake fake) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseIntegrityProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: SingleChildScrollView(child: DataHealthCard()),
          ),
        ),
      ),
    );
    return fake;
  }

  testWidgets('nothing runs until asked; a clean result says so', (
    tester,
  ) async {
    await pump(tester, _Fake(IntegrityReport(const [], checkedAt: when)));
    expect(find.textContaining('No problems found'), findsNothing);
    await tester.tap(find.text('Check data health'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No problems found'), findsOneWidget);
    expect(find.text('Repair what can be repaired'), findsNothing);
  });

  testWidgets('lists problems with counts and offers a confirmed repair', (
    tester,
  ) async {
    final fake = await pump(
      tester,
      _Fake(
        IntegrityReport(const [
          IntegrityIssue(
            code: 'payment_without_transaction',
            severity: IssueSeverity.warning,
            title: 'Bill payments whose transaction was removed',
            count: 2,
            repairable: true,
            advice: 'Repair marks them unpaid again.',
          ),
          IntegrityIssue(
            code: 'foreign_keys',
            severity: IssueSeverity.critical,
            title: 'Records point at things that no longer exist',
            count: 1,
          ),
        ], checkedAt: when),
      ),
    );
    await tester.tap(find.text('Check data health'));
    await tester.pumpAndSettle();
    expect(find.textContaining('(2)'), findsOneWidget);
    expect(find.textContaining('(1)'), findsOneWidget);

    await tester.tap(find.text('Repair what can be repaired'));
    await tester.pumpAndSettle();
    expect(fake.repairs, 0); // asks first
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fake.repairs, 0);

    await tester.tap(find.text('Repair what can be repaired'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Repair'));
    await tester.pumpAndSettle();
    expect(fake.repairs, 1);
    expect(find.text('Repaired 2 records.'), findsOneWidget);
    expect(find.textContaining('No problems found'), findsOneWidget);
  });

  testWidgets('a failing check says so without exposing the error', (
    tester,
  ) async {
    await pump(
      tester,
      _Fake(IntegrityReport(const [], checkedAt: when), failCheck: true),
    );
    await tester.tap(find.text('Check data health'));
    await tester.pumpAndSettle();
    expect(find.text('The check could not be completed.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });
}
