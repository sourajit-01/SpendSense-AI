/// Pure integer arithmetic for shared expenses. Tie-break by participant ID.
enum SplitMode { equal, percentage, exact }

Map<String, int> splitMinor(
  int total,
  List<String> members,
  SplitMode mode, {
  Map<String, int> weights = const {},
}) {
  final ids = members.toSet().toList()..sort();
  if (total <= 0 ||
      ids.isEmpty ||
      ids.length != members.length ||
      ids.any((id) => id.isEmpty)) {
    throw const FormatException(
      'Choose participants and enter a positive amount.',
    );
  }
  if (mode != SplitMode.equal &&
      (weights.length != ids.length ||
          ids.any((id) => !weights.containsKey(id) || weights[id]! < 0))) {
    throw const FormatException('Enter a valid split for every participant.');
  }
  if (mode == SplitMode.exact) {
    if (weights.values.fold<BigInt>(
          BigInt.zero,
          (s, n) => s + BigInt.from(n),
        ) !=
        BigInt.from(total)) {
      throw const FormatException('Exact shares must add up to the expense.');
    }
    return {for (final id in ids) id: weights[id]!};
  }
  final denominator = mode == SplitMode.equal ? ids.length : 10000;
  if (mode == SplitMode.percentage &&
      (weights.values.any((v) => v > 10000) ||
          weights.values.fold<int>(0, (s, n) => s + n) != 10000)) {
    throw const FormatException('Percentages must add up to 100%.');
  }
  final shares = <String, int>{};
  final remainders = <String, int>{};
  final divisor = BigInt.from(denominator);
  var left = total;
  for (final id in ids) {
    final numerator =
        BigInt.from(total) *
        BigInt.from(mode == SplitMode.equal ? 1 : weights[id]!);
    final base = (numerator ~/ divisor).toInt();
    shares[id] = base;
    remainders[id] = (numerator % divisor).toInt();
    left -= base;
  }
  ids.sort((a, b) {
    final cmp = remainders[b]!.compareTo(remainders[a]!);
    return cmp == 0 ? a.compareTo(b) : cmp;
  });
  for (var i = 0; i < left; i++) {
    shares.update(ids[i], (base) => base + 1);
  }
  return shares;
}

typedef Settlement = ({String from, String to, int amount});

/// Computes settlement suggestions; these entries never initiate payment.
List<Settlement> suggestSettlements(Map<String, int> balances) {
  if (balances.values.fold<BigInt>(BigInt.zero, (s, n) => s + BigInt.from(n)) !=
      BigInt.zero) {
    throw const FormatException('Balances must add up to zero.');
  }
  final open = Map<String, int>.of(balances);
  final creditors = open.keys.where((id) => open[id]! > 0).toList()..sort();
  final debtors = open.keys.where((id) => open[id]! < 0).toList()..sort();
  final result = <Settlement>[];
  var i = 0, j = 0;
  while (i < debtors.length && j < creditors.length) {
    final from = debtors[i], to = creditors[j];
    final debt = -open[from]!, credit = open[to]!;
    final amount = debt < credit ? debt : credit;
    result.add((from: from, to: to, amount: amount));
    open[from] = open[from]! + amount;
    open[to] = open[to]! - amount;
    if (open[from] == 0) i++;
    if (open[to] == 0) j++;
  }
  return result;
}
