/// A user-facing validation or business-rule failure. [message] is safe to
/// show in the UI (never contains stack traces or SQL).
class FinanceException implements Exception {
  const FinanceException(this.message);
  final String message;
  @override
  String toString() => message;
}
