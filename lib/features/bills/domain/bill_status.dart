import '../../recurring_transactions/domain/recurrence.dart';

enum BillStatus {
  paid('Paid'),
  upcoming('Upcoming'),
  dueSoon('Due soon'),
  overdue('Overdue');

  const BillStatus(this.label);
  final String label;
}

/// [nextDue] null means a one-off bill that has been paid. A bill is "due
/// soon" within its reminder window, and overdue once the due date has passed.
BillStatus billStatus({
  required DateTime? nextDue,
  required int reminderDays,
  required DateTime now,
}) {
  if (nextDue == null) return BillStatus.paid;
  final d = daysBetween(now, nextDue);
  if (d < 0) return BillStatus.overdue;
  if (d <= reminderDays) return BillStatus.dueSoon;
  return BillStatus.upcoming;
}
