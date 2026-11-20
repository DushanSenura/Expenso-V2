import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Opens the on-device SQLite database. drift_flutter picks native SQLite on
/// mobile/desktop and a WASM implementation on web (requires the sqlite3.wasm
/// and drift_worker.js assets to be served for web builds).
QueryExecutor openConnection() => driftDatabase(name: 'expenso_v2');
