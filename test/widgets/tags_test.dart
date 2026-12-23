import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/tags/data/tag_repository.dart';
import 'package:expenso_v2/features/tags/presentation/tags_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 3, 10);
  TagSummary summary(String name, int n, {bool archived = false, int? color}) =>
      TagSummary(
        tag: Tag(id: name, name: name, colorValue: color, isArchived: archived),
        transactionCount: n,
        lastAt: n == 0 ? null : now,
      );

  Future<void> pump(
    WidgetTester tester,
    List<TagSummary> items, {
    Brightness brightness = Brightness.light,
  }) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tagDirectoryProvider.overrideWith(
            (ref, arg) => Stream.value(
              items
                  .where(
                    (s) => s.tag.name.toLowerCase().contains(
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
          home: const TagsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final b in Brightness.values) {
    testWidgets('lists tags with usage (${b.name})', (tester) async {
      await pump(tester, [
        summary('food', 3),
        summary('unused', 0),
      ], brightness: b);
      expect(find.text('food'), findsOneWidget);
      expect(find.textContaining('3 transactions'), findsOneWidget);
      expect(find.textContaining('0 transactions'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('empty and no-match states', (tester) async {
    await pump(tester, const []);
    expect(find.text('No tags yet'), findsOneWidget);
    expect(find.text('Add tag'), findsOneWidget);
  });

  testWidgets('search narrows the list', (tester) async {
    await pump(tester, [summary('food', 1), summary('trip', 2)]);
    await tester.enterText(find.byType(TextField), 'tri');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('trip'), findsOneWidget);
    expect(find.text('food'), findsNothing);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
  });

  testWidgets('the add dialog offers a name and colour choices and cancels', (
    tester,
  ) async {
    await pump(tester, const []);
    await tester.tap(find.text('Add tag'));
    await tester.pumpAndSettle();
    expect(find.text('New tag'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Colour option'),
      findsNWidgets(tagPalette.length),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('New tag'), findsNothing);
  });
}
