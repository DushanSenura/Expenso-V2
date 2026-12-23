import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/database_provider.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/core/security/pin_hasher.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:expenso_v2/features/notifications/data/notification_gateway.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A widget test against a REAL in-memory database.
///
/// Native SQLite needs real time, so every database call a test makes goes
/// through [run] (which uses `tester.runAsync`), and [settle] lets queued
/// stream updates reach the widgets.
class RealDbApp {
  RealDbApp._(this.tester, this.db, this.container, this.router);
  final WidgetTester tester;
  final AppDatabase db;
  final ProviderContainer container;
  final GoRouter router;
  Directory? _tmp;
  static final _open = <RealDbApp>[];

  /// Runs database work (reads and writes) while the widgets are mounted.
  ///
  /// It runs in the widgets' own (fake-clock) zone and pumps frames until it
  /// finishes: work started from `runAsync` can wait on a stream query that
  /// is itself waiting on the fake clock, and the test deadlocks.
  Future<T> run<T>(Future<T> Function() f) => write(f);

  Future<T> write<T>(Future<T> Function() f) async {
    T? result;
    Object? error;
    StackTrace? trace;
    var done = false;
    unawaited(
      f().then(
        (v) {
          result = v;
          done = true;
        },
        onError: (Object e, StackTrace s) {
          error = e;
          trace = s;
          done = true;
        },
      ),
    );
    for (var i = 0; i < 100 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    if (!done) fail('database write did not finish');
    if (error != null) Error.throwWithStackTrace(error!, trace!);
    return result as T;
  }

  /// Unmounts the app and releases the database. Drift cancels its streams
  /// with zero-length timers, so this must run inside the test body (before
  /// the framework checks for pending timers).
  bool _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _open.remove(this);
    await tester.pumpWidget(const SizedBox());
    // Provider streams cancel here; drift schedules zero-length timers for it.
    container.dispose();
    router.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await db.close();
      await _tmp?.delete(recursive: true);
    });
  }

  /// A few real-time yields and frames, for timers (e.g. search debounce)
  /// followed by database streams.
  static Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// For screens with endless animations (loaders, carousels): lets streams
  /// deliver and a few frames pass without waiting for the animation to end.
  Future<void> settleLoosely() async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  /// Pumps until database streams and navigation have settled.
  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
  }

  static Future<RealDbApp> open(
    WidgetTester tester, {
    required List<RouteBase> routes,
    String initial = '/',
    Size size = const Size(420, 900),
    Map<String, Object> prefs = const {},
    Future<void> Function(AppDatabase db)? seed,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool settleFully = true,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final sp = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final tmp = await tester.runAsync(
      () => Directory.systemTemp.createTemp('expenso_w_'),
    );
    await tester.runAsync(() async {
      await db.seedDefaultCategories();
      if (seed != null) await seed(db);
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(initialLocation: initial, routes: routes);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        appDatabaseProvider.overrideWithValue(db),
        secretStoreProvider.overrideWithValue(MemorySecretStore()),
        pinHasherProvider.overrideWithValue(const PinHasher(iterations: 10)),
        notificationGatewayProvider.overrideWithValue(
          NoopNotificationGateway(),
        ),
        receiptStoreProvider.overrideWith(
          (ref) => DirectoryReceiptStore(Directory('${tmp!.path}/receipts')),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light(),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    final app = RealDbApp._(tester, db, container, router);
    app._tmp = tmp;
    _open.add(app);
    if (settleFully) {
      await app.settle();
    } else {
      await app.settleLoosely();
    }
    return app;
  }

  /// A cash account in LKR with a balance, created through the real repository.
  static Future<String> seedAccount(
    AppDatabase db, {
    String name = 'Wallet',
    int opening = 100000,
    Currency currency = Currency.lkr,
    String type = 'cash',
  }) => AccountRepository(db).create(
    name: name,
    type: type,
    currency: currency,
    openingBalanceMinor: opening,
  );
}

/// Like [testWidgets], and always releases every [RealDbApp] opened inside.
void realDbTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      for (final a in [...RealDbApp._open].reversed) {
        await a.close();
      }
      RealDbApp._open.clear();
    }
  });
}
