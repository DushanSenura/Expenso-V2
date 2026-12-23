import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/audit/data/audit_repository.dart';
import 'package:expenso_v2/features/audit/domain/audit_describe.dart';
import 'package:expenso_v2/features/audit/presentation/audit_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRepo implements AuditRepository {
  _FakeRepo(this.logs);
  final List<AuditLog> logs;
  final seen = <AuditFilter>[];

  @override
  Stream<List<AuditLog>> watch(AuditFilter f, {int limit = 50}) {
    seen.add(f);
    final q = f.query.toLowerCase();
    return Stream.value([
      for (final l in logs)
        if ((f.groups.isEmpty ||
                f.groups.any((g) => g.entityTypes.contains(l.entityType))) &&
            (q.isEmpty ||
                l.action.contains(q) ||
                l.entityType.contains(q) ||
                (l.detail ?? '').toLowerCase().contains(q)))
          l,
    ]);
  }

  @override
  Future<Map<String, AuditReference>> referencesFor(List<AuditLog> l) async => {
    for (final x in l)
      if (x.entityType == 'account')
        x.id: AuditReference('Wallet', '/accounts/${x.entityId}'),
  };

  @override
  Future<int> count() async => logs.length;
}

void main() {
  AuditLog log(
    String id,
    String type,
    String action,
    DateTime at, {
    String? detail,
    String eid = 'e1',
  }) => AuditLog(
    id: id,
    entityType: type,
    entityId: eid,
    action: action,
    detail: detail,
    createdAt: at,
  );

  final logs = [
    log('1', 'account', 'update', DateTime(2026, 3, 10, 14, 5), eid: 'a1'),
    log(
      '2',
      'transaction',
      'delete',
      DateTime(2026, 3, 10, 9),
      detail: 'expense',
      eid: 't9',
    ),
    log('3', 'security', 'pin_changed', DateTime(2026, 3, 9, 18), eid: 'app'),
    log(
      '4',
      'goal',
      'contribute',
      DateTime(2026, 3, 8, 8),
      detail: 'manual 250000',
      eid: 'g1',
    ),
  ];

  Future<_FakeRepo> pump(
    WidgetTester tester, {
    List<AuditLog>? data,
    Brightness brightness = Brightness.light,
    bool hide = false,
  }) async {
    SharedPreferences.setMockInitialValues({if (hide) 'hide_balances': true});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeRepo(data ?? logs);
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          auditRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light(),
          home: const AuditHistoryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  for (final b in Brightness.values) {
    testWidgets('lists activity grouped by day (${b.name})', (tester) async {
      await pump(tester, brightness: b);
      expect(find.text('Account updated'), findsOneWidget);
      expect(find.text('Transaction deleted'), findsOneWidget);
      expect(find.text('PIN changed'), findsOneWidget);
      expect(
        find.textContaining('Wallet'),
        findsOneWidget,
      ); // resolved reference
      expect(find.textContaining('not tamper-proof'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('empty log explains itself', (tester) async {
    await pump(tester, data: const []);
    expect(find.text('No activity yet'), findsOneWidget);
  });

  testWidgets('a group chip filters and an unmatched search says so', (
    tester,
  ) async {
    final repo = await pump(tester);
    final chips = find.descendant(
      of: find.byType(ListView).first,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Security'),
      200,
      scrollable: chips,
    );
    await tester.tap(find.text('Security'));
    await tester.pumpAndSettle();
    expect(find.text('PIN changed'), findsOneWidget);
    expect(find.text('Account updated'), findsNothing);
    expect(repo.seen.last.groups, {AuditGroup.security});
    await tester.tap(find.text('Security')); // off again
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
  });

  testWidgets(
    'details show type, action, record and a link for existing records',
    (tester) async {
      await pump(tester);
      await tester.tap(find.text('Account updated'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsOneWidget);
      expect(find.text('Account'), findsOneWidget);
      expect(find.text('Wallet'), findsWidgets);
      expect(find.text('Open record'), findsOneWidget);
    },
  );

  testWidgets('a deleted record says so and offers no link', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Transaction deleted'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No longer exists'), findsOneWidget);
    expect(find.text('Open record'), findsNothing);
  });

  testWidgets('app-level events show no record rows', (tester) async {
    await pump(tester);
    await tester.tap(find.text('PIN changed'));
    await tester.pumpAndSettle();
    expect(find.text('Reference'), findsNothing);
    expect(find.text('Open record'), findsNothing);
  });

  testWidgets('privacy mode hides money figures in details', (tester) async {
    await pump(tester, hide: true);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('contribution added'));
    await tester.pumpAndSettle();
    expect(find.textContaining('250000'), findsNothing);
    expect(find.textContaining('Hidden'), findsOneWidget);
  });
}
