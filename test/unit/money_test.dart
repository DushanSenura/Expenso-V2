import 'package:expenso_v2/core/money/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parse is exact and avoids floating point', () {
    expect(Money.parse('0.10', Currency.usd).minorUnits, 10);
    expect(
      (Money.parse('0.1', Currency.usd) + Money.parse('0.2', Currency.usd))
          .minorUnits,
      30,
    );
    expect(Money.parse('1,234.50', Currency.lkr).minorUnits, 123450);
    expect(Money.parse('500', Currency.jpy).minorUnits, 500);
  });

  test('rejects excess precision and bad input', () {
    expect(() => Money.parse('1.234', Currency.usd), throwsFormatException);
    expect(() => Money.parse('1.5', Currency.jpy), throwsFormatException);
    expect(() => Money.parse('abc', Currency.usd), throwsFormatException);
  });

  test('currency mismatch throws', () {
    expect(
      () => Money.parse('1', Currency.usd) + Money.parse('1', Currency.lkr),
      throwsArgumentError,
    );
  });

  test('allocate sums exactly', () {
    final parts = Money.parse('100.00', Currency.usd).allocate(3);
    expect(parts.fold<int>(0, (a, m) => a + m.minorUnits), 10000);
  });

  test('format', () {
    expect(Money.parse('284750', Currency.lkr).format(), 'LKR 284,750.00');
    expect(Money.parse('-5.05', Currency.usd).format(), r'-$5.05');
  });
}
