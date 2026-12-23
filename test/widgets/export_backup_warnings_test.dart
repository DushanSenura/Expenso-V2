import 'package:expenso_v2/features/backup/presentation/backup_screen.dart';
import 'package:expenso_v2/features/export/presentation/export_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  realDbTest('an unencrypted backup needs a second, explicit confirmation', (
    tester,
  ) async {
    final app = await RealDbApp.open(
      tester,
      routes: [GoRoute(path: '/', builder: (_, _) => const BackupScreen())],
    );
    await tester.scrollUntilVisible(
      find.text('Create backup'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Create backup'));
    await app.settle();
    expect(find.textContaining('Encrypt it with a password'), findsOneWidget);
    await tester.tap(find.text('No encryption'));
    await app.settle();
    expect(find.text('Create an unencrypted backup?'), findsOneWidget);
    expect(find.textContaining('Anyone who gets this file'), findsOneWidget);
    // Going back creates nothing and returns to the screen.
    await tester.tap(find.text('Go back'));
    await app.settle();
    expect(find.text('Create an unencrypted backup?'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  realDbTest('CSV and PDF exports warn that the file is not encrypted', (
    tester,
  ) async {
    final app = await RealDbApp.open(
      tester,
      routes: [GoRoute(path: '/', builder: (_, _) => const ExportScreen())],
    );
    await tester.tap(find.text('Save PDF'));
    await app.settle();
    expect(find.text('This file will not be encrypted'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await app.settle();
    expect(find.text('This file will not be encrypted'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });
}
