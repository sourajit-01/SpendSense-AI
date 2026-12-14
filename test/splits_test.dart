import 'package:flutter_test/flutter_test.dart';
import 'package:spendsense/core/splits.dart';

void main() {
  test('equal allocations preserve every minor unit with sorted ties', () {
    expect(splitMinor(101, ['C', 'A', 'B'], SplitMode.equal), {
      'A': 34,
      'B': 34,
      'C': 33,
    });
  });
  test('weighted splits use largest remainders and exact splits validate', () {
    expect(
      splitMinor(
        101,
        ['a', 'b'],
        SplitMode.percentage,
        weights: {'a': 3333, 'b': 6667},
      ),
      {'a': 34, 'b': 67},
    );
    expect(
      splitMinor(100, ['a', 'b'], SplitMode.exact, weights: {'a': 1, 'b': 99}),
      {'a': 1, 'b': 99},
    );
    expect(
      () => splitMinor(
        100,
        ['a', 'b'],
        SplitMode.exact,
        weights: {'a': 1, 'b': 98},
      ),
      throwsFormatException,
    );
    expect(
      () => splitMinor(
        100,
        ['a', 'b'],
        SplitMode.percentage,
        weights: {'a': 10001, 'b': -1},
      ),
      throwsFormatException,
    );
  });
  test('settlement suggestions zero the ledger and validate net total', () {
    final balances = {'a': -101, 'b': 70, 'c': 31};
    final settlements = suggestSettlements(balances);
    for (final transfer in settlements) {
      balances.update(transfer.from, (n) => n + transfer.amount);
      balances.update(transfer.to, (n) => n - transfer.amount);
    }
    expect(balances.values.every((n) => n == 0), isTrue);
    expect(() => suggestSettlements({'a': 1}), throwsFormatException);
  });
}
