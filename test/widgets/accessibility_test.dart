import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:expenso_v2/design_system/clay/clay_button.dart';

import '../helpers/app_harness.dart';

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  group('large text', () {
    for (final scale in [1.5, 2.0]) {
      testWidgets('tabs lay out without overflow at ${scale}x text', (
        tester,
      ) async {
        await pumpExpenso(tester, textScale: scale);
        expect(tester.takeException(), isNull, reason: 'Home at ${scale}x');
        for (final tab in ['Budgets', 'Goals', 'More']) {
          await openTab(tester, tab);
          expect(tester.takeException(), isNull, reason: '$tab at ${scale}x');
        }
      });
    }

    testWidgets('quick actions sheet stays usable at 2x text', (tester) async {
      await pumpExpenso(tester, textScale: 2.0);
      // At 2x text the row sits under the nav bar until the page scrolls.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ClayButton, 'More'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Transfer money'), findsOneWidget);
    });
  });

  group('screen reader semantics', () {
    testWidgets('navigation items are announced as selectable buttons', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpExpenso(tester);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Home').first),
        matchesSemantics(
          label: 'Home',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('progress rings announce what they measure and their value', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpExpenso(tester);
      await openTab(tester, 'Budgets');
      final ring = find.bySemanticsLabel(RegExp('Groceries budget'));
      expect(ring, findsWidgets);
      final node = tester.getSemantics(ring.first);
      expect(node.value, contains('%'));
      handle.dispose();
    });

    testWidgets('the notification bell reports its unread count', (
      tester,
    ) async {
      await pumpExpenso(tester);
      expect(find.byTooltip('Notifications, 2 unread'), findsOneWidget);
    });
  });

  group('platform guidelines', () {
    for (final mode in [Brightness.light, Brightness.dark]) {
      testWidgets(
        'home meets tap-target, label and contrast guidelines (${mode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          await pumpExpenso(tester, brightness: mode);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        },
      );

      testWidgets(
        'budgets, goals and more meet the guidelines (${mode.name})',
        (tester) async {
          final handle = tester.ensureSemantics();
          await pumpExpenso(tester, brightness: mode);
          for (final tab in ['Budgets', 'Goals', 'More']) {
            await openTab(tester, tab);
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
              reason: tab,
            );
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
              reason: tab,
            );
            await expectLater(
              tester,
              meetsGuideline(textContrastGuideline),
              reason: tab,
            );
          }
          handle.dispose();
        },
      );
    }
  });
}
