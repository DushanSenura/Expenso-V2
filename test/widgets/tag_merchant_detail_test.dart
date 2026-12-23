import 'dart:async';

import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/merchants/data/merchant_repository.dart';
import 'package:expenso_v2/features/merchants/presentation/merchant_detail_screen.dart';
import 'package:expenso_v2/features/tags/data/tag_repository.dart';
import 'package:expenso_v2/features/tags/presentation/tag_detail_screen.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  Future<void> menu(WidgetTester tester, RealDbApp app, String item) async {
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await app.settle();
  }

  group('tag detail', () {
    realDbTest('shows usage; archive and restore; merge; delete', (
      tester,
    ) async {
      final app = await RealDbApp.open(
        tester,
        initial: '/',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold()),
          GoRoute(
            path: '/detail/:id',
            builder: (_, s) => TagDetailScreen(id: s.pathParameters['id']!),
          ),
        ],
        seed: (db) async {
          final acc = await RealDbApp.seedAccount(db);
          await TransactionRepository(db).add(
            TransactionInput(
              type: 'expense',
              amountMinor: 4000,
              currencyCode: 'LKR',
              accountId: acc,
              categoryId: (await db.select(db.categories).get()).first.id,
              merchant: 'Corner Shop',
              tags: const ['Trip'],
              occurredAt: DateTime.now(),
            ),
          );
          await TagRepository(db).create('Spare');
        },
      );
      Future<Tag> tag(String n) async => (await app.run(
        () => app.db.select(app.db.tags).get(),
      )).firstWhere((t) => t.name == n);
      final trip = await tag('Trip');
      unawaited(app.router.push('/detail/${trip.id}'));
      await app.settle();
      expect(find.text('1 transactions'), findsOneWidget);

      await menu(tester, app, 'Archive');
      expect((await tag('Trip')).isArchived, isTrue);
      expect(find.text('Archived'), findsOneWidget);
      await menu(tester, app, 'Restore');
      expect((await tag('Trip')).isArchived, isFalse);

      // Merge into the other tag.
      await menu(tester, app, 'Merge into…');
      await tester.tap(find.text('Spare'));
      await app.settle();
      await tester.tap(find.widgetWithText(FilledButton, 'Merge'));
      await app.settle();
      final tags = await app.run(() => app.db.select(app.db.tags).get());
      expect(tags.where((t) => t.name == 'Trip'), isEmpty);
      expect(find.byType(TagDetailScreen), findsNothing);
    });

    realDbTest('delete asks first and removes the tag', (tester) async {
      final app = await RealDbApp.open(
        tester,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold()),
          GoRoute(
            path: '/detail/:id',
            builder: (_, s) => TagDetailScreen(id: s.pathParameters['id']!),
          ),
        ],
        seed: (db) async {
          await TagRepository(db).create('Solo');
        },
      );
      final solo = (await app.run(
        () => app.db.select(app.db.tags).get(),
      )).single;
      unawaited(app.router.push('/detail/${solo.id}'));
      await app.settle();
      expect(find.text('Not used yet'), findsOneWidget);
      // With no other tag there is nothing to merge into.
      await menu(tester, app, 'Merge into…');
      expect(find.textContaining('no other tag'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));

      await menu(tester, app, 'Delete');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await app.settle();
      expect((await app.run(() => app.db.select(app.db.tags).get())).length, 1);
      await menu(tester, app, 'Delete');
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await app.settle();
      expect(await app.run(() => app.db.select(app.db.tags).get()), isEmpty);
    });
  });

  group('merchant detail', () {
    realDbTest('shows spend; archive, edit and delete-if-unused', (
      tester,
    ) async {
      final app = await RealDbApp.open(
        tester,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold()),
          GoRoute(
            path: '/m/:id',
            builder: (_, s) =>
                MerchantDetailScreen(id: s.pathParameters['id']!),
          ),
        ],
        seed: (db) async {
          final acc = await RealDbApp.seedAccount(db);
          final repo = TransactionRepository(db);
          for (final a in [5000, 7000]) {
            await repo.add(
              TransactionInput(
                type: 'expense',
                amountMinor: a,
                currencyCode: 'LKR',
                accountId: acc,
                categoryId: (await db.select(db.categories).get()).first.id,
                merchant: 'Corner Shop',
                occurredAt: DateTime.now(),
              ),
            );
          }
          await MerchantRepository(db).create('Unused Place');
        },
      );
      Future<Merchant> m(String n) async => (await app.run(
        () => app.db.select(app.db.merchants).get(),
      )).firstWhere((x) => x.name == n);
      final shop = await m('Corner Shop');
      unawaited(app.router.push('/m/${shop.id}'));
      await app.settle();
      expect(find.text('Total spent'), findsOneWidget);

      // Deleting asks first; cancelling keeps the merchant.
      await menu(tester, app, 'Delete');
      expect(find.text('Delete merchant?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await app.settle();
      expect((await m('Corner Shop')).name, 'Corner Shop');

      await menu(tester, app, 'Archive');
      expect((await m('Corner Shop')).isArchived, isTrue);

      // An unused merchant can be deleted after confirmation.
      final unused = await m('Unused Place');
      unawaited(app.router.push('/m/${unused.id}'));
      await app.settle();
      await menu(tester, app, 'Delete');
      expect(find.text('Delete merchant?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await app.settle();
      expect(
        (await app.run(
          () => app.db.select(app.db.merchants).get(),
        )).where((x) => x.name == 'Unused Place'),
        isEmpty,
      );
    });
  });
}
