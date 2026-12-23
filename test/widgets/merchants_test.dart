import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/categories/data/category_repository.dart';
import 'package:expenso_v2/features/merchants/data/merchant_repository.dart';
import 'package:expenso_v2/features/merchants/presentation/merchants_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime(2026, 3, 10);
  final cat = Category(
    id: 'c1',
    name: 'Groceries',
    kind: 'expense',
    colorValue: 0xFF22C55E,
    iconKey: 'groceries',
    isArchived: false,
    createdAt: now,
  );
  MerchantSummary summary(String name, int n, {bool archived = false}) =>
      MerchantSummary(
        merchant: Merchant(
          id: name,
          name: name,
          defaultCategoryId: 'c1',
          isArchived: archived,
          createdAt: now,
        ),
        transactionCount: n,
        lastAt: n == 0 ? null : now,
        spentByCurrency: n == 0 ? const {} : {'LKR': 250000},
      );

  Future<void> pump(
    WidgetTester tester,
    List<MerchantSummary> items, {
    Brightness brightness = Brightness.light,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          allCategoriesProvider.overrideWith((ref) => Stream.value([cat])),
          merchantDirectoryProvider.overrideWith(
            (ref, arg) => Stream.value(
              items
                  .where(
                    (s) => s.merchant.name.toLowerCase().contains(
                      arg.query.toLowerCase(),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
        child: MaterialApp(
          theme: brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light(),
          home: const MerchantsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final b in Brightness.values) {
    testWidgets('lists merchants with count, category and spend (${b.name})', (
      tester,
    ) async {
      await pump(tester, [
        summary('Keells', 3),
        summary('Quiet', 0),
      ], brightness: b);
      expect(find.text('Keells'), findsOneWidget);
      expect(find.textContaining('3 transactions'), findsOneWidget);
      expect(find.textContaining('Groceries'), findsWidgets);
      expect(find.textContaining('2,500'), findsOneWidget);
      expect(find.textContaining('0 transactions'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('empty directory explains itself and offers to add', (
    tester,
  ) async {
    await pump(tester, const []);
    expect(find.text('No merchants yet'), findsOneWidget);
    expect(find.text('Add merchant'), findsOneWidget);
  });

  testWidgets('search narrows the list and shows a no-match state', (
    tester,
  ) async {
    await pump(tester, [summary('Keells', 1), summary('Uber', 2)]);
    await tester.enterText(find.byType(TextField), 'ube');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Uber'), findsOneWidget);
    expect(find.text('Keells'), findsNothing);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
  });

  testWidgets(
    'the add dialog offers a name and a default category and can be cancelled',
    (tester) async {
      await pump(tester, const []);
      await tester.tap(find.text('Add merchant'));
      await tester.pumpAndSettle();
      expect(find.text('New merchant'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Default category (optional)'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1)); // controller disposal
      expect(find.text('New merchant'), findsNothing);
    },
  );
}
