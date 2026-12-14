import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendsense/core/ledger.dart';
import 'package:spendsense/features/analytics.dart';
import 'package:spendsense/features/reports.dart';

Map<String, dynamic> entry(
  String title,
  String date,
  int amount, {
  String type = 'expense',
  String currency = 'INR',
}) => {
  'title': title,
  'date': date,
  'currency': currency,
  'type': type,
  'amountMinor': amount,
  'category': 'Food',
  'method': 'UPI',
  'walletId': currency.toLowerCase(),
};

void main() {
  test('currency filtered summary excludes internal transfers', () async {
    final ledger = Ledger();
    addTearDown(ledger.dispose);
    await ledger.upsert('wallets', {
      'id': 'inr',
      'name': 'INR wallet',
      'currency': 'INR',
      'openingMinor': 1000,
    });
    await ledger.upsert('wallets', {
      'id': 'destination',
      'name': 'Other INR wallet',
      'currency': 'INR',
      'openingMinor': 0,
    });
    await ledger.upsert('wallets', {
      'id': 'usd',
      'name': 'USD wallet',
      'currency': 'USD',
      'openingMinor': 100,
    });
    await ledger.upsert('transactions', entry('Food', '2026-09-02', 1900));
    await ledger.upsert('transactions', {
      ...entry('Transfer', '2026-09-02', 500, type: 'transfer'),
      'toWalletId': 'destination',
    });
    await ledger.upsert(
      'transactions',
      entry('Foreign', '2026-09-02', 7500, currency: 'USD'),
    );
    await ledger.upsert(
      'transactions',
      entry('Salary', '2026-09-02', 100000, type: 'income'),
    );
    await ledger.upsert(
      'transactions',
      entry('Next month', '2026-10-01', 2900),
    );
    final rows = reportTransactions(
      ledger,
      'INR',
      LedgerPeriod.month(DateTime(2026, 9)),
    );
    final report = SpendSummary(rows);
    expect(rows, hasLength(3));
    expect(report.expenses, 1900);
    expect(report.income, 100000);
    expect(report.net, 98100);
    expect(report.categories, {'Food': 1900});
  });

  test('forecast ignores partial month and requires 3 completed months', () {
    final sample = [
      entry('Meal', '2026-09-02', 15000),
      entry('Meal', '2026-10-03', 25000),
      entry('Meal', '2026-11-06', 20000),
      entry('Meal', '2026-12-02', 90000),
    ];
    final period = DateTime(2026, 12, 9);
    final model = SpendForecast.fromRows(sample, period);
    expect(model?.monthlyMinor, 20000);
    expect(model?.byCategory, {'Food': 20000});
    expect(SpendForecast.fromRows(sample.sublist(1), period), isNull);
  });

  test('CSV handles commas, escaped text, multiline and formula hardening', () {
    final csv = spendCsv(
      [
        entry('Coffee, "tea"\nand cake', '2026-09-02', 1900),
        entry('=HYPERLINK("bad")', '2026-09-03', 200),
      ],
      {'inr': 'Cash'},
    );
    final rows = parseSpendCsv('\uFEFF$csv');
    expect(rows.first, csvHeaders);
    expect(rows[1][1], 'Coffee, "tea"\nand cake');
    expect(rows[1][7], 'Cash');
    expect(rows[2][1], "'=HYPERLINK(\"bad\")");
    expect(() => parseSpendCsv('"bad'), throwsFormatException);
    expect(() => parseSpendCsv('"bad"quote'), throwsFormatException);
  });

  test('PDF preserves negative net and escapes text; supports extra pages', () {
    final bytes = spendPdf(
      [
        for (var i = 0; i < 100; i++)
          entry('Cafe (A) \\ special', '2026-09-02', 1250),
      ],
      'INR',
      'Sept',
    );
    final contents = ascii.decode(bytes);
    expect(contents, startsWith('%PDF-1.4\n'));
    expect(contents, contains(r'Cafe \(A\) \\ special'));
    expect(contents, contains('Net cash flow: INR -1,250.00'));
    expect(contents, contains(' /Count 3 '));
    final path = Platform.environment['SPEND_ANALYTICS_TEST_PDF'];
    if (path != null) File(path).writeAsBytesSync(bytes);
  });

  testWidgets('analytics chart and report controls render from records', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 850));
    final ledger = Ledger();
    addTearDown(ledger.dispose);
    await ledger.upsert('wallets', {
      'id': 'inr',
      'name': 'Cash',
      'currency': 'INR',
      'openingMinor': 0,
    });
    await ledger.upsert(
      'transactions',
      entry('Coffee', DateTime.now().toIso8601String(), 10000),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AnalyticsPage(ledger: ledger)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Analytics'), findsOneWidget);
    expect(find.text('Money in & out'), findsOneWidget);
    expect(find.text('Six-month trend'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(MaterialApp(home: ReportsPage(ledger: ledger)));
    await tester.pumpAndSettle();
    expect(find.text('Reports & import'), findsOneWidget);
    expect(find.text('Share PDF report'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
