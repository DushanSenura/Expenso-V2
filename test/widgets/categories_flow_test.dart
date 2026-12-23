import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/categories/presentation/categories_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  Future<RealDbApp> open(WidgetTester tester) => RealDbApp.open(
    tester,
    routes: [GoRoute(path: '/', builder: (_, _) => const CategoriesScreen())],
  );

  Future<List<Category>> all(RealDbApp app) =>
      app.run(() => app.db.select(app.db.categories).get());

  Future<void> saveDialog(WidgetTester tester, RealDbApp app) async {
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await app.settle();
    await tester.pump(const Duration(seconds: 1));
  }

  realDbTest('create a parent, then a subcategory under it', (tester) async {
    final app = await open(tester);
    await tester.tap(find.text('Add category'));
    await app.settle();
    await tester.enterText(find.byType(TextField).last, 'Hobbies');
    await saveDialog(tester, app);
    expect(find.text('Hobbies'), findsOneWidget);

    await tester.tap(find.byTooltip('More actions for Hobbies'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add subcategory'));
    await app.settle();
    expect(find.text('New subcategory'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Crafts');
    await saveDialog(tester, app);

    final rows = await all(app);
    final parent = rows.firstWhere((c) => c.name == 'Hobbies');
    final child = rows.firstWhere((c) => c.name == 'Crafts');
    expect(child.parentId, parent.id);
    expect(child.kind, 'expense');
    expect(find.text('Crafts'), findsOneWidget);
    expect(find.textContaining('1 subcategories'), findsOneWidget);
  });

  realDbTest('duplicate names under one parent are refused with a message', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.tap(find.text('Add category'));
    await app.settle();
    await tester.enterText(find.byType(TextField).last, 'Hobbies');
    await saveDialog(tester, app);
    await tester.tap(find.text('Add category'));
    await app.settle();
    await tester.enterText(find.byType(TextField).last, 'hobbies');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await app.settle();
    expect(find.text('That category already exists.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await app.settle();
    await tester.pump(const Duration(seconds: 1));
  });

  realDbTest('search finds a subcategory and keeps its parent visible', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.tap(find.text('Add category'));
    await app.settle();
    await tester.enterText(find.byType(TextField).last, 'Hobbies');
    await saveDialog(tester, app);
    await tester.tap(find.byTooltip('More actions for Hobbies'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add subcategory'));
    await app.settle();
    await tester.enterText(find.byType(TextField).last, 'Crafts');
    await saveDialog(tester, app);

    await tester.enterText(find.byType(TextField).first, 'craft');
    await tester.pumpAndSettle();
    expect(find.text('Crafts'), findsOneWidget);
    expect(find.text('Hobbies'), findsOneWidget);
    expect(find.text('Transport'), findsNothing);
  });

  realDbTest(
    'archiving a parent archives its subcategories; delete is guarded',
    (tester) async {
      final app = await open(tester);
      await tester.tap(find.text('Add category'));
      await app.settle();
      await tester.enterText(find.byType(TextField).last, 'Hobbies');
      await saveDialog(tester, app);
      await tester.tap(find.byTooltip('More actions for Hobbies'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add subcategory'));
      await app.settle();
      await tester.enterText(find.byType(TextField).last, 'Crafts');
      await saveDialog(tester, app);

      await tester.tap(find.byTooltip('More actions for Hobbies'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await app.settle();
      final rows = await all(app);
      expect(rows.firstWhere((c) => c.name == 'Crafts').isArchived, isTrue);

      // Deleting a parent that still has a subcategory is refused.
      await tester.tap(find.byTooltip('More actions for Hobbies'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await app.settle();
      expect(find.textContaining('in use'), findsOneWidget);
      expect((await all(app)).where((c) => c.name == 'Hobbies'), hasLength(1));
    },
  );
}
