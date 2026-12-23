import 'dart:async';

import 'package:expenso_v2/features/recurring_transactions/data/recurring_service.dart';
import 'package:expenso_v2/features/recurring_transactions/domain/recurrence.dart';
import 'package:expenso_v2/features/recurring_transactions/presentation/recurring_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  realDbTest('history, skip, post now, pause and resume', (tester) async {
    final app = await RealDbApp.open(
      tester,
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: '/rule/:id',
          builder: (_, s) =>
              RecurringDetailScreen(ruleId: s.pathParameters['id']!),
        ),
      ],
      seed: (db) async {
        await RealDbApp.seedAccount(db);
      },
    );
    final acc = (await app.run(
      () => app.db.select(app.db.accounts).get(),
    )).single;
    final cat = (await app.run(
      () => app.db.select(app.db.categories).get(),
    )).firstWhere((c) => c.kind == 'expense');
    final svc = app.container.read(recurringServiceProvider);
    // Two missed monthly occurrences that ask for confirmation.
    final start = DateTime.now().subtract(const Duration(days: 40));
    final ruleId = await app.write(
      () => svc.create(
        type: 'expense',
        name: 'Gym',
        amountMinor: 350000,
        accountId: acc.id,
        categoryId: cat.id,
        frequency: Frequency.monthly,
        startDate: DateTime(start.year, start.month, start.day),
      ),
    );
    await app.write(svc.reconcile);
    unawaited(app.router.push<void>('/rule/$ruleId'));
    await app.settle();
    expect(find.text('Gym'), findsWidgets);
    expect(find.text('Asks for confirmation'), findsOneWidget);
    expect(find.byTooltip('Skip'), findsWidgets);

    await tester.tap(find.byTooltip('Skip').first);
    await app.settle();
    await tester.tap(find.byTooltip('Post now').first);
    await app.settle();
    final occ = await app.run(
      () => app.db.select(app.db.recurringOccurrences).get(),
    );
    expect(
      occ.map((o) => o.status).toSet(),
      containsAll(['skipped', 'posted']),
    );
    expect(
      await app.run(() => app.db.select(app.db.transactions).get()),
      hasLength(1),
    );

    await tester.tap(find.byTooltip('Pause'));
    await app.settle();
    expect(find.text('Paused'), findsOneWidget);
    await tester.tap(find.byTooltip('Resume'));
    await app.settle();
    expect(find.text('Paused'), findsNothing);
  });
}
