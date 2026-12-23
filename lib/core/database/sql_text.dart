import 'package:drift/drift.dart';

/// Case-insensitive "contains" for user-typed search text.
///
/// Uses `instr()`, a literal substring test, so `%` and `_` typed by the user
/// are ordinary characters (with `LIKE` they would act as wildcards and a
/// search for "%" would match everything). A NULL column never matches.
Expression<bool> containsText(Expression<String> column, String needle) =>
    FunctionCallExpression<int>('instr', [
      column.lower(),
      Variable.withString(needle.toLowerCase()),
    ]).isBiggerThanValue(0);
