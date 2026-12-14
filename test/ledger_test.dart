import 'package:flutter_test/flutter_test.dart';

import '../lib/core/ledger.dart';

Map<String, dynamic> wallet(String id, String currency, [int opening = 0]) => {
  'id': id,
  'name': id,
  'currency': currency,
  'openingMinor': opening,
};

Map<String, dynamic> tx(
  String id,
  String type,
  int amount, {
  String wallet = 'cash',
  String? to,
  String currency = 'INR',
  String category = 'Groceries',
  String date = '2026-12-09T12:00:00Z',
}) => {
  'id': id,
  'title': id,
  'type': type,
  'amountMinor': amount,
  'walletId': wallet,
  'toWalletId': ?to,
  'currency': currency,
  'category': category,
  'date': date,
};

void main() {
  test('precision safe money input, currency-specific decimal places, and Indian grouping', () {
    expect(parseMinor('0.1') + parseMinor('0.2'), 30);
    expect(parseMinor(' -12.34 '), -1234);
    expect(parseMinor('12', currency: 'JPY'), 12);
    expect(parseMinor('12.345', currency: 'KWD'), 12345);
    expect(() => parseMinor('12.1', currency: 'JPY'), throwsFormatException);
    expect(() => parseMinor('NaN'), throwsFormatException);
    expect(() => parseMinor('0.001'), throwsFormatException);
    expect(() => parseMinor('9999999999999999'), throwsFormatException);
    expect(formatMoney(123456789, 'INR'), '₹12,34,567.89');
    expect(formatMoney(-123, 'USD'), r'−$1.23');
    expect(formatMoney(1099, 'JPY'), '¥1,099');
  });

  test('wallet edits, transfers and currencies do not double count', () async {
    final ledger = Ledger();
    addTearDown(ledger.dispose);
    await ledger.upsert('wallets', wallet('cash', 'INR', 10000));
    await ledger.upsert('wallets', wallet('bank', 'INR'));
    await ledger.upsert('wallets', wallet('usd', 'USD', 10000));
    await ledger.upsert('transactions', tx('salary', 'income', 30000));
    await ledger.upsert('transactions', tx('food', 'expense', 5000));
    await ledger.upsert(
      'transactions',
      tx('rebalance', 'transfer', 18000, to: 'bank'),
    );
    await ledger.upsert(
      'transactions',
      tx('usd-food', 'expense', 1600, wallet: 'usd', currency: 'USD'),
    );
    expect(ledger.walletBalanceMinor('cash'), 17000);
    expect(ledger.walletBalanceMinor('bank'), 18000);
    expect(ledger.balanceMinor('INR'), 35000);
    expect(ledger.balanceMinor('USD'), 8400);
    expect(ledger.totals('INR'), (incomeMinor: 30000, expenseMinor: 5000));
    expect(ledger.categoryExpenses('INR'), {'Groceries': 5000});
    await ledger.upsert('transactions', tx('food', 'expense', 5500));
    expect(ledger.balanceMinor('INR'), 34500);
    await ledger.remove('transactions', 'food');
    expect(ledger.balanceMinor('INR'), 40000);
    await expectLater(ledger.remove('wallets', 'cash'), throwsFormatException);
    await expectLater(
      ledger.upsert('transactions', tx('fx', 'transfer', 100, to: 'usd')),
      throwsFormatException,
    );
    await expectLater(
      ledger.upsert('transactions', tx('negative', 'expense', -1)),
      throwsFormatException,
    );
    expect(ledger.rows('transactions').length, 3);
  });

  test(
    'uses half-open reports and stores savings without bank movements',
    () async {
      final ledger = Ledger();
      addTearDown(ledger.dispose);
      await ledger.upsert('wallets', wallet('cash', 'INR', 150000));
      await ledger.upsert(
        'transactions',
        tx('nov', 'expense', 1500, date: '2026-11-30T23:59:59Z'),
      );
      await ledger.upsert(
        'transactions',
        tx('dec', 'expense', 3000, date: '2026-12-01T00:00:00Z'),
      );
      await ledger.upsert(
        'transactions',
        tx('jan', 'expense', 5000, date: '2027-01-01T00:00:00Z'),
      );
      final totals = ledger.totals(
        'INR',
        from: DateTime.utc(2026, 12),
        until: DateTime.utc(2027),
      );
      expect(totals.expenseMinor, 3000);
      final before = ledger.balanceMinor('INR');
      await ledger.upsert('goals', {
        'id': 'laptop',
        'name': 'Laptop',
        'currency': 'INR',
        'targetMinor': 500000,
      });
      await ledger.upsert('contributions', {
        'goalId': 'laptop',
        'amountMinor': 8000,
        'currency': 'INR',
        'date': DateTime.utc(2026, 12, 9).toIso8601String(),
      });
      expect(ledger.goalSavedMinor('laptop'), 8000);
      expect(ledger.balanceMinor('INR'), before);
    },
  );

  test('retry after an offline write, apply remote metadata, and preserve deletion', () async {
    final sent = <Map<String, dynamic>>[];
    var connected = false;
    final ledger = Ledger(
      scope: 'uid-1',
      writeCloud: (record) async {
        if (!connected) throw StateError('Offline');
        sent.add(record);
      },
    );
    addTearDown(ledger.dispose);
    await ledger.upsert('wallets', wallet('cash', 'INR'));
    await ledger.sync();
    expect(ledger.pendingSync, 1);
    expect(ledger.syncError, isNotNull);
    connected = true;
    await ledger.sync();
    expect(ledger.pendingSync, 0);
    await ledger.upsert('transactions', {
      ...tx('food', 'expense', 2200),
      'receiptPath': 'private/device/photo.png',
    });
    await ledger.sync();
    final first = sent.last;
    expect(first['data'], isNot(contains('receiptPath')));
    final stamp = first['updatedAt'] as int;
    await ledger.merge([
      {
        ...first,
        'updatedAt': stamp + 3,
        'data': {...first['data'] as Map, 'note': 'Synced edit'},
      },
    ]);
    expect(ledger.row('transactions', 'food')?['note'], 'Synced edit');
    expect(
      ledger.row('transactions', 'food')?['receiptPath'],
      'private/device/photo.png',
    );
    await ledger.remove('transactions', 'food');
    await ledger.sync();
    expect(sent.last['removed'], true);
    await ledger.merge([first]);
    expect(ledger.row('transactions', 'food'), isNull);
  });
  testWidgets(
    'pending writes retry when connectivity returns without a new edit',
    (tester) async {
      var connected = false;
      var writes = 0;
      final ledger = Ledger(
        scope: 'uid-2',
        writeCloud: (_) async {
          writes++;
          if (!connected) throw StateError('offline');
        },
      );
      addTearDown(ledger.dispose);
      await ledger.upsert('wallets', wallet('cash', 'INR'));
      await ledger.sync();
      expect(ledger.pendingSync, 1);
      expect(writes, 1);
      connected = true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(writes, 2);
      expect(ledger.pendingSync, 0);
      expect(ledger.syncError, isNull);
    },
  );
}
