import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendsense/core/ledger.dart';
import 'package:spendsense/features/groups.dart';

void main() {
  testWidgets('creates a group, splits an expense and records a settlement', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final ledger = Ledger();
    addTearDown(ledger.dispose);
    await tester.pumpWidget(
      MaterialApp(home: GroupsPage(ledger: ledger, cloudReady: false)),
    );
    await tester.tap(find.text('Create expense group'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Weekend trip');
    await tester.enterText(find.byType(TextFormField).at(1), 'Asha, Manu');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(ledger.rows('localGroups'), hasLength(1));
    await tester.tap(find.text('Weekend trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add shared expense'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Cafe');
    await tester.enterText(find.byType(TextFormField).at(1), '101');
    await tester.tap(find.text('Save expense'));
    await tester.pumpAndSettle();
    expect(ledger.rows('localGroupExpenses').single['shares'], {
      'Asha': 5050,
      'Manu': 5050,
    });
    expect(find.text('Manu → Asha'), findsOneWidget);
    await tester.tap(find.text('Mark settled'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    expect(ledger.rows('localGroupSettlements').single['amountMinor'], 5050);
    expect(find.text('No outstanding balances.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
