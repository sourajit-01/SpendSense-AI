import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendsense/core/ledger.dart';
import 'package:spendsense/features/money_tools.dart';

void main() {
  test('wallet balances transfer matching currency once in each direction', () {
    const a = {'id': 'a', 'currency': 'INR', 'openingMinor': 1000};
    const b = {'id': 'b', 'currency': 'INR', 'openingMinor': 0};
    const transactions = <MoneyRow>[
      {
        'type': 'transfer',
        'walletId': 'a',
        'toWalletId': 'b',
        'currency': 'INR',
        'amountMinor': 350,
      },
      {
        'type': 'expense',
        'walletId': 'a',
        'currency': 'USD',
        'amountMinor': 100,
      },
      {
        'type': 'income',
        'walletId': 'a',
        'currency': 'INR',
        'amountMinor': 500,
      },
    ];
    expect(walletBalanceMinor(a, transactions), 1150);
    expect(walletBalanceMinor(b, transactions), 350);
  });

  test('budget amount excludes transfers, other currencies, and exclusive period end', () {
    const budget = {
      'limitMinor': 10000,
      'currency': 'INR',
      'period': 'Custom',
      'start': '2026-12-01',
      'end': '2026-12-15',
      'category': 'Food and dining',
    };
    final date = DateTime(2026, 12, 15);
    const rows = <MoneyRow>[
      {
        'type': 'expense',
        'currency': 'INR',
        'amountMinor': 3250,
        'date': '2026-12-15',
        'category': 'Food and dining',
      },
      {
        'type': 'expense',
        'currency': 'USD',
        'amountMinor': 400,
        'date': '2026-12-15',
        'category': 'Food and dining',
      },
      {
        'type': 'transfer',
        'currency': 'INR',
        'amountMinor': 550,
        'date': '2026-12-15',
        'category': 'Food and dining',
      },
      {
        'type': 'expense',
        'currency': 'INR',
        'amountMinor': 700,
        'date': '2026-12-16',
        'category': 'Food and dining',
      },
      {
        'type': 'expense',
        'currency': 'INR',
        'amountMinor': 820,
        'date': '2026-12-15',
        'category': 'Other',
      },
    ];
    expect(spendingForBudget(budget, rows, date), 3250);
    expect(availableBudget(budget, rows, date), 10000);
  });

  test('rollover considers at most the previously covered period', () {
    const budget = {
      'limitMinor': 10000,
      'currency': 'INR',
      'period': 'Monthly',
      'rollover': true,
      'createdAt': '2026-10-15',
    };
    final date = DateTime(2026, 12, 2);
    const rows = <MoneyRow>[
      {
        'type': 'expense',
        'currency': 'INR',
        'amountMinor': 4000,
        'date': '2026-11-10',
      },
    ];
    expect(availableBudget(budget, rows, date), 16000);
    expect(
      availableBudget({...budget, 'createdAt': '2026-11-02'}, rows, date),
      10000,
    );
  });

  test('monthly bills recover the original due day after February', () {
    const bill = {'id': 'rent', 'start': '2028-01-31', 'cadence': 'Monthly'};
    final first = nextOccurrence(bill, []);
    expect(first, DateTime(2028, 1, 31));
    final second = nextOccurrence(bill, [
      {'id': recurringTransactionId(bill, first!)},
    ]);
    expect(second, DateTime(2028, 2, 29));
    final third = nextOccurrence(bill, [
      {'id': recurringTransactionId(bill, first)},
      {'id': recurringTransactionId(bill, second!)},
      {'id': recurringTransactionId(bill, second)},
    ]);
    expect(third, DateTime(2028, 3, 31));
  });

  testWidgets(
    'adds a wallet and records a recurring payment only after confirmation',
    (tester) async {
      final ledger = Ledger();
      addTearDown(ledger.dispose);
      await tester.pumpWidget(MaterialApp(home: MoneyTools(ledger: ledger)));
      await tester.tap(find.text('Add wallet').first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Cash box',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Opening balance'),
        '100',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(ledger.rows('wallets').single['openingMinor'], 10000);

      final wallet = ledger.rows('wallets').single;
      await ledger.upsert('recurring', {
        'id': 'bill1',
        'name': 'Internet',
        'currency': 'INR',
        'amountMinor': 1250,
        'walletId': wallet['id'],
        'start': '2026-12-01',
        'cadence': 'Monthly',
      });
      await tester.tap(find.text('Recurring & bills'));
      await tester.pumpAndSettle();
      final mark = find.text('Mark paid');
      await tester.ensureVisible(mark);
      await tester.tap(mark);
      await tester.pumpAndSettle();
      expect(ledger.rows('transactions'), isEmpty);
      await tester.tap(find.text('Record payment'));
      await tester.pumpAndSettle();
      expect(ledger.rows('transactions').single['amountMinor'], 1250);
      expect(ledger.rows('transactions').single['id'], 'bill_bill1_2026-12-01');
      expect(tester.takeException(), isNull);
    },
  );
}
