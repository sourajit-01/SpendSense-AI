import 'package:flutter_test/flutter_test.dart';
import 'package:spendsense/features/money_tools.dart';
import 'package:spendsense/features/reminders.dart';

void main() {
  test('no schedules are generated until a reminder is enabled', () {
    expect(
      planReminders(
        now: DateTime(2026, 12, 9, 20),
        daily: false,
        bills: false,
        recurring: [],
        transactions: [],
      ),
      isEmpty,
    );
  });

  test('same-day bills share a slot and paused and paid bills are skipped', () {
    final now = DateTime(2026, 12, 9, 11);
    final due = DateTime(2026, 12, 10);
    final paid = {
      'id': 'paid',
      'start': due.toIso8601String(),
      'cadence': 'Yearly',
    };
    final slots = planReminders(
      now: now,
      daily: true,
      bills: true,
      recurring: [
        for (final id in ['rent', 'phone'])
          {'id': id, 'start': due.toIso8601String()},
        {
          'id': 'paused',
          'paused': true,
          'start': DateTime(2026, 12, 13).toIso8601String(),
        },
        paid,
      ],
      transactions: [
        {'id': recurringTransactionId(paid, due)},
      ],
    );
    expect(
      slots.where((slot) => slot.bill).single.when,
      DateTime(2026, 12, 10, 9),
    );
    expect(slots.where((slot) => !slot.bill).length, 28);
    expect(slots.map((slot) => slot.id).toSet().length, slots.length);
    expect(slots.every((slot) => slot.when.isAfter(now)), isTrue);
  });
}
