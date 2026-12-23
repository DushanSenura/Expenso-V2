import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/design_system/components/error_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_harness.dart';

void main() {
  group('ErrorState', () {
    Widget host(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    );

    testWidgets('explains the problem in plain words and retries', (
      tester,
    ) async {
      var retries = 0;
      await tester.pumpWidget(
        host(ErrorState(what: 'bills', onRetry: () => retries++)),
      );
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.textContaining('Could not load bills.'), findsOneWidget);
      expect(find.textContaining('data is safe'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(retries, 1);
    });

    testWidgets('no retry button when nothing can be retried', (tester) async {
      await tester.pumpWidget(host(const ErrorState(what: 'bills')));
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('compact form fits a narrow card at large text', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(260, 400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: ErrorState(
                compact: true,
                what: 'upcoming items',
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('is announced to screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(const ErrorState(what: 'bills')));
      expect(tester.getSemantics(find.text('Something went wrong')), isNotNull);
      handle.dispose();
    });

    testWidgets('never prints exception details', (tester) async {
      await tester.pumpWidget(host(const ErrorState(what: 'bills')));
      expect(find.textContaining('Exception'), findsNothing);
      expect(find.textContaining('SqliteException'), findsNothing);
    });
  });

  group('layout sweep', () {
    const sizes = {
      'small phone': Size(320, 568),
      'phone': Size(390, 844),
      'tablet': Size(820, 1180),
      'desktop': Size(1366, 768),
    };
    for (final e in sizes.entries) {
      for (final dark in [false, true]) {
        testWidgets(
          '${e.key}, ${dark ? 'dark' : 'light'}, solid surfaces: every tab '
          'lays out without overflow',
          (tester) async {
            await pumpExpenso(
              tester,
              size: e.value,
              brightness: dark ? Brightness.dark : Brightness.light,
              prefs: {'reduce_transparency': true},
              textScale: 1.3,
            );
            expect(tester.takeException(), isNull, reason: 'Home');
            for (final tab in ['Budgets', 'Goals', 'More']) {
              await tester.tap(find.text(tab).last);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: tab);
            }
          },
        );
      }
    }

    for (final dark in [false, true]) {
      testWidgets('solid surfaces meet contrast and tap-target guidelines '
          '(${dark ? 'dark' : 'light'})', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpExpenso(
          tester,
          brightness: dark ? Brightness.dark : Brightness.light,
          prefs: {'reduce_transparency': true},
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  });
}
