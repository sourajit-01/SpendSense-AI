import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendsense/core/ledger.dart';
import 'package:spendsense/features/transactions.dart';

void main() {
  test('receipt extraction excludes subtotal and invalid date', () {
    final result = extractReceiptSuggestion(
      'Tax Invoice\nCampus Café\n31/02/2026\nSubtotal 123.00\nGST 12.00\nGrand Total\n₹135.00',
    );
    expect(result.merchant, 'Campus Café');
    expect(result.amount, '135.00');
    expect(result.date, isNull);
    final uncertain = extractReceiptSuggestion('Campus Books\nSubtotal 1500');
    expect(uncertain.amount, isNull);
  });

  test('voice parsing handles merchant category, dates, and ambiguity', () {
    final today = DateTime(2026, 12, 9, 15);
    final food = parseVoiceTransaction(
      'I spent 250 rupees on food yesterday.',
      now: today,
    );
    expect(food.amount, '250');
    expect(food.currency, 'INR');
    expect(food.category, 'Food and dining');
    expect(food.type, 'expense');
    expect(food.date, DateTime(2026, 12, 8, 15));
    final salary = parseVoiceTransaction('Received 10,000 rupees as salary.');
    expect(salary.amount, '10000');
    expect(salary.type, 'income');
    expect(salary.category, 'Salary');
    expect(parseVoiceTransaction('Paid 200 or 300 rupees').amount, isNull);
    expect(parseVoiceTransaction('Paid 2 thousand rupees').amount, isNull);
    expect(parseVoiceTransaction('Paid −20 rupees').amount, isNull);
    expect(parseVoiceTransaction('Paid 125.5 yen').amount, isNull);
    expect(parseVoiceTransaction('Paid 60 dollars in INR').amount, isNull);
  });

  testWidgets('dictation requires review and does not write automatically', (
    tester,
  ) async {
    final ledger = Ledger();
    addTearDown(ledger.dispose);
    await ledger.upsert('wallets', {
      'id': 'cash',
      'name': 'Cash',
      'currency': 'INR',
      'openingMinor': 50000,
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showTransactionEditor(
                context,
                ledger,
                recognizeVoice: () async => 'I spent 250 rupees on food today.',
              ),
              child: const Text('Add transaction'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Add transaction'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Enter by voice'),
      170,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Enter by voice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter by voice'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Review voice entry'), findsOneWidget);
    expect(ledger.rows('transactions'), isEmpty);
    await tester.tap(find.text('Use suggestion'));
    await tester.pumpAndSettle();
    expect(ledger.rows('transactions'), isEmpty);
    await tester.scrollUntilVisible(
      find.text('Amount (INR)'),
      -170,
      scrollable: find.byType(Scrollable).first,
    );
    final amount = find.widgetWithText(TextFormField, 'Amount (INR)');
    expect(tester.widget<TextFormField>(amount).controller!.text, '250');
  });

  testWidgets('records paise and then searches for the transaction', (
    tester,
  ) async {
    final ledger = Ledger();
    addTearDown(ledger.dispose);
    await ledger.upsert('wallets', {
      'id': 'cash',
      'name': 'Cash',
      'currency': 'INR',
      'openingMinor': 20000,
    });
    await tester.pumpWidget(
      MaterialApp(home: TransactionsPage(ledger: ledger)),
    );
    expect(find.text('Nothing recorded yet'), findsOneWidget);
    await tester.tap(find.text('Add transaction'));
    await tester.pumpAndSettle();
    final title = find.widgetWithText(TextFormField, 'Title');
    final amount = find.widgetWithText(TextFormField, 'Amount (INR)');
    await tester.enterText(title, 'Campus lunch');
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '25.50');
    await tester.scrollUntilVisible(
      find.text('Save transaction'),
      170,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Save transaction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save transaction'));
    await tester.pumpAndSettle();
    expect(ledger.rows('transactions').single['amountMinor'], 2550);
    expect(ledger.walletBalanceMinor('cash'), 17450);
    expect(find.text('Campus lunch'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'no matching result');
    await tester.pumpAndSettle();
    expect(find.text('No matching transactions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
