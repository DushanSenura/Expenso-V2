import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/categories/data/category_repository.dart';
import 'package:expenso_v2/features/merchants/data/merchant_repository.dart';
import 'package:expenso_v2/features/merchants/presentation/merchants_screen.dart';
import 'package:expenso_v2/features/tags/data/tag_repository.dart';
import 'package:expenso_v2/features/tags/presentation/tags_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The directory screens added in Phases 3-5 must fail gracefully and survive
/// the smallest phones with the largest text.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget home,
    Override over, {
    Size size = const Size(420, 900),
    double scale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          allCategoriesProvider.overrideWith((ref) => Stream.value(const [])),
          over,
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: w!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('merchants: a failed load offers a retry that works', (
    tester,
  ) async {
    var fail = true;
    var loads = 0;
    await pump(
      tester,
      const MerchantsScreen(),
      merchantDirectoryProvider.overrideWith((ref, arg) {
        loads++;
        return fail
            ? Stream<List<MerchantSummary>>.error(StateError('boom'))
            : Stream.value(const <MerchantSummary>[]);
      }),
    );
    expect(find.text('Something went wrong'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing); // no raw errors
    fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Something went wrong'), findsNothing);
    expect(loads, greaterThan(1));
  });

  testWidgets('tags: a failed load offers a retry that works', (tester) async {
    var fail = true;
    await pump(
      tester,
      const TagsScreen(),
      tagDirectoryProvider.overrideWith(
        (ref, arg) => fail
            ? Stream<List<TagSummary>>.error(StateError('boom'))
            : Stream.value(const <TagSummary>[]),
      ),
    );
    expect(find.text('Something went wrong'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Something went wrong'), findsNothing);
  });

  for (final (name, scale) in [('1x', 1.0), ('2x text', 2.0)]) {
    final now = DateTime(2026, 3, 10);
    testWidgets('merchants fit a 320 px phone at $name', (tester) async {
      final merchants = [
        for (final n in [
          'A very long merchant name that keeps going and going',
          'Shop',
        ])
          MerchantSummary(
            merchant: Merchant(
              id: n,
              name: n,
              isArchived: false,
              createdAt: now,
            ),
            transactionCount: 12,
            lastAt: now,
            spentByCurrency: const {'LKR': 123456789},
          ),
      ];
      await pump(
        tester,
        const MerchantsScreen(),
        merchantDirectoryProvider.overrideWith(
          (ref, arg) => Stream.value(merchants),
        ),
        size: const Size(320, 568),
        scale: scale,
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('A very long'), findsOneWidget);
    });

    testWidgets('tags fit a 320 px phone at $name', (tester) async {
      final tags = [
        for (final n in ['A tag with a really quite long name indeed', 'x'])
          TagSummary(
            tag: Tag(id: n, name: n, isArchived: false),
            transactionCount: 3,
            lastAt: now,
          ),
      ];
      await pump(
        tester,
        const TagsScreen(),
        tagDirectoryProvider.overrideWith((ref, arg) => Stream.value(tags)),
        size: const Size(320, 568),
        scale: scale,
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('A tag with'), findsOneWidget);
    });
  }
}
