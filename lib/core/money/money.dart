import 'package:intl/intl.dart';

/// Currency metadata. [decimals] is the number of minor-unit digits.
class Currency {
  const Currency(this.code, this.symbol, this.decimals);
  final String code;
  final String symbol;
  final int decimals;

  static const lkr = Currency('LKR', 'LKR', 2);
  static const usd = Currency('USD', r'$', 2);
  static const eur = Currency('EUR', '€', 2);
  static const gbp = Currency('GBP', '£', 2);
  static const inr = Currency('INR', '₹', 2);
  static const jpy = Currency('JPY', '¥', 0);

  static const supported = [lkr, usd, eur, gbp, inr, jpy];

  /// 10^decimals, for converting minor units to a display-only number.
  double get factor {
    var f = 1.0;
    for (var i = 0; i < decimals; i++) {
      f *= 10;
    }
    return f;
  }

  static Currency byCode(String code) =>
      supported.firstWhere((c) => c.code == code, orElse: () => lkr);

  @override
  bool operator ==(Object other) => other is Currency && other.code == code;
  @override
  int get hashCode => code.hashCode;
}

/// Immutable money value stored as integer minor units (no floating point).
/// Arithmetic across different currencies throws; convert explicitly first.
class Money implements Comparable<Money> {
  const Money(this.minorUnits, this.currency);

  const Money.zero(this.currency) : minorUnits = 0;

  /// Parses a user-entered decimal string exactly, without using doubles.
  factory Money.parse(String input, Currency currency) {
    final cleaned = input.trim().replaceAll(',', '');
    if (cleaned.isEmpty) throw const FormatException('Enter an amount.');
    final match = RegExp(r'^(-)?(\d*)(?:\.(\d*))?$').firstMatch(cleaned);
    if (match == null ||
        (match.group(2)!.isEmpty && (match.group(3) ?? '').isEmpty)) {
      throw FormatException('Invalid amount: $input');
    }
    final neg = match.group(1) != null;
    final whole = int.parse(match.group(2)!.isEmpty ? '0' : match.group(2)!);
    var frac = match.group(3) ?? '';
    if (frac.length > currency.decimals) {
      throw FormatException(
        '${currency.code} allows ${currency.decimals} decimal places',
      );
    }
    frac = frac.padRight(currency.decimals, '0');
    var factor = 1;
    for (var i = 0; i < currency.decimals; i++) {
      factor *= 10;
    }
    final fracVal = frac.isEmpty ? 0 : int.parse(frac);
    final total = whole * factor + fracVal;
    return Money(neg ? -total : total, currency);
  }

  final int minorUnits;
  final Currency currency;

  bool get isZero => minorUnits == 0;
  bool get isNegative => minorUnits < 0;

  void _check(Money o) {
    if (o.currency != currency) {
      throw ArgumentError(
        'Currency mismatch: ${currency.code} vs ${o.currency.code}',
      );
    }
  }

  Money operator +(Money o) {
    _check(o);
    return Money(minorUnits + o.minorUnits, currency);
  }

  Money operator -(Money o) {
    _check(o);
    return Money(minorUnits - o.minorUnits, currency);
  }

  Money operator -() => Money(-minorUnits, currency);

  Money abs() => Money(minorUnits.abs(), currency);

  /// Multiplies by an integer ratio [num]/[den], rounding half away from zero.
  Money scale(int num, int den) {
    final n = minorUnits * num;
    final q = n ~/ den;
    final r = n.remainder(den).abs() * 2;
    final adj = r >= den.abs() ? (n.isNegative == den.isNegative ? 1 : -1) : 0;
    return Money(q + adj, currency);
  }

  /// Percentage of [other] this value represents (0 if other is zero).
  double ratioOf(Money other) {
    _check(other);
    if (other.minorUnits == 0) return 0;
    return minorUnits / other.minorUnits;
  }

  /// Splits into [parts] shares that sum exactly to this amount.
  List<Money> allocate(int parts) {
    final base = minorUnits ~/ parts;
    var rem = minorUnits - base * parts;
    return List.generate(parts, (i) {
      final extra = rem > 0 ? 1 : 0;
      if (rem > 0) rem--;
      return Money(base + extra, currency);
    });
  }

  String toDecimalString() {
    final d = currency.decimals;
    final abs = minorUnits.abs().toString().padLeft(d + 1, '0');
    final whole = abs.substring(0, abs.length - d);
    final frac = d == 0 ? '' : '.${abs.substring(abs.length - d)}';
    return '${isNegative ? '-' : ''}$whole$frac';
  }

  String format({bool withSymbol = true}) {
    final f = NumberFormat.decimalPatternDigits(
      decimalDigits: currency.decimals,
    );
    var factor = 1;
    for (var i = 0; i < currency.decimals; i++) {
      factor *= 10;
    }
    final abs = minorUnits.abs();
    final whole = f.format(abs ~/ factor).split('.').first;
    final frac = currency.decimals == 0
        ? ''
        : '.${(abs % factor).toString().padLeft(currency.decimals, '0')}';
    final sign = isNegative ? '-' : '';
    final space = currency.symbol.length > 1 ? ' ' : '';
    return withSymbol
        ? '$sign${currency.symbol}$space$whole$frac'
        : '$sign$whole$frac';
  }

  @override
  int compareTo(Money other) {
    _check(other);
    return minorUnits.compareTo(other.minorUnits);
  }

  @override
  bool operator ==(Object other) =>
      other is Money &&
      other.minorUnits == minorUnits &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(minorUnits, currency);

  @override
  String toString() => 'Money(${toDecimalString()} ${currency.code})';
}
