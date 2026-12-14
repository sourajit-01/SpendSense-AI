import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/ledger.dart';

typedef MoneyRow = Map<String, dynamic>;

const _panels = ['Wallets', 'Budgets', 'Savings goals', 'Recurring & bills'];
const _icons = [
  Icons.account_balance_wallet_outlined,
  Icons.pie_chart_outline,
  Icons.flag_outlined,
  Icons.event_repeat_outlined,
];
const _currencies = ['INR', 'USD', 'EUR', 'GBP', 'JPY', 'AED', 'CAD', 'AUD'];
const _walletTypes = [
  'Cash',
  'Bank account',
  'Credit card',
  'UPI wallet',
  'Savings account',
  'Other',
];
const _categories = [
  'Food and dining',
  'Groceries',
  'Transportation',
  'Shopping',
  'Entertainment',
  'Education',
  'Healthcare',
  'Bills and utilities',
  'Rent',
  'Subscriptions',
  'Travel',
  'Fitness',
  'Personal care',
  'Family',
  'Gifts',
  'Other',
];
const _payments = [
  'Cash',
  'UPI',
  'Debit card',
  'Credit card',
  'Bank transfer',
  'Digital wallet',
  'Other',
];

String _s(MoneyRow row, String key, [String fallback = '']) =>
    row[key] is String ? row[key] as String : fallback;
int _i(MoneyRow row, String key) => row[key] is int ? row[key] as int : 0;
DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime? _date(MoneyRow row, String key) =>
    DateTime.tryParse(_s(row, key))?.toLocal();
String _displayDate(DateTime? day) => day == null ? 'No date' : _key(day);

int walletBalanceMinor(MoneyRow wallet, Iterable<MoneyRow> transactions) {
  var total = _i(wallet, 'openingMinor');
  final id = _s(wallet, 'id');
  final currency = _s(wallet, 'currency', 'INR');
  for (final t in transactions) {
    if (_s(t, 'currency', 'INR') != currency) continue;
    final type = _s(t, 'type');
    final amount = _i(t, 'amountMinor');
    if (_s(t, 'walletId') == id) {
      if (type == 'income') total += amount;
      if (type == 'expense' || type == 'transfer') total -= amount;
    }
    if (type == 'transfer' && _s(t, 'toWalletId') == id) total += amount;
  }
  return total;
}

(DateTime, DateTime)? budgetRange(
  MoneyRow budget,
  DateTime now, {
  int offset = 0,
}) {
  now = _day(now);
  switch (_s(budget, 'period', 'Monthly')) {
    case 'Weekly':
      final first = DateTime(
        now.year,
        now.month,
        now.day - now.weekday + 1 + 7 * offset,
      );
      return (first, DateTime(first.year, first.month, first.day + 7));
    case 'Custom':
      final start = _date(budget, 'start'), end = _date(budget, 'end');
      if (start == null || end == null || end.isBefore(start) || offset != 0)
        return null;
      return (_day(start), DateTime(end.year, end.month, end.day + 1));
    default:
      return (
        DateTime(now.year, now.month + offset),
        DateTime(now.year, now.month + offset + 1),
      );
  }
}

int spendingForBudget(
  MoneyRow budget,
  Iterable<MoneyRow> rows,
  DateTime now, {
  int offset = 0,
}) {
  final range = budgetRange(budget, now, offset: offset);
  if (range == null) return 0;
  final category = _s(budget, 'category', 'All categories');
  return rows
      .where((t) {
        final when = _date(t, 'date');
        return _s(t, 'type') == 'expense' &&
            _s(t, 'currency', 'INR') == _s(budget, 'currency', 'INR') &&
            (category == 'All categories' || _s(t, 'category') == category) &&
            when != null &&
            !when.isBefore(range.$1) &&
            when.isBefore(range.$2);
      })
      .fold<int>(0, (sum, t) => sum + _i(t, 'amountMinor'));
}

int availableBudget(MoneyRow budget, Iterable<MoneyRow> rows, DateTime today) {
  final limit = _i(budget, 'limitMinor');
  if (budget['rollover'] != true || _s(budget, 'period') == 'Custom')
    return limit;
  final previous = budgetRange(budget, today, offset: -1);
  final first = _date(budget, 'createdAt');
  // A budget must have covered a whole prior period before that period can
  // contribute a carryover. Carryover is capped at one period's unused base.
  if (previous == null || first == null || _day(first).isAfter(previous.$1))
    return limit;
  return limit +
      math.max(0, limit - spendingForBudget(budget, rows, today, offset: -1));
}

DateTime occurrenceAt(DateTime anchor, String cadence, int occurrence) {
  if (cadence == 'Daily' || cadence == 'Weekly')
    return DateTime(
      anchor.year,
      anchor.month,
      anchor.day + occurrence * (cadence == 'Weekly' ? 7 : 1),
    );
  final month = DateTime(
    anchor.year,
    anchor.month + occurrence * (cadence == 'Yearly' ? 12 : 1),
  );
  final last = DateTime(month.year, month.month + 1, 0).day;
  return DateTime(month.year, month.month, math.min(anchor.day, last));
}

String recurringTransactionId(MoneyRow bill, DateTime when) =>
    'bill_${_s(bill, 'id')}_${_key(when)}';

DateTime? nextOccurrence(MoneyRow bill, Iterable<MoneyRow> transactions) {
  final start = _date(bill, 'start');
  if (start == null) return null;
  final paid = transactions.map((row) => _s(row, 'id')).toSet();
  final cadence = _s(bill, 'cadence', 'Monthly');
  for (var count = 0; count < 100000; count++) {
    final candidate = occurrenceAt(start, cadence, count);
    if (!paid.contains(recurringTransactionId(bill, candidate)))
      return candidate;
  }
  return null;
}

class MoneyTools extends StatefulWidget {
  const MoneyTools({super.key, required this.ledger, this.initialTab = 0});
  final Ledger ledger;
  final int initialTab;
  @override
  State<MoneyTools> createState() => _MoneyToolsState();
}

class _MoneyToolsState extends State<MoneyTools> {
  late int _tab = widget.initialTab.clamp(0, 3);
  final _busyBills = <String>{};
  Ledger get ledger => widget.ledger;
  List<MoneyRow> _rows(String name) => ledger.rows(name);
  List<MoneyRow> get _transactions => _rows('transactions');

  void _snack(String message) {
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _delete(String collection, MoneyRow row) async {
    final id = _s(row, 'id');
    if (collection == 'wallets' &&
        (_transactions.any(
              (t) => _s(t, 'walletId') == id || _s(t, 'toWalletId') == id,
            ) ||
            _rows('recurring').any((t) => _s(t, 'walletId') == id))) {
      _snack(
        'Move or remove linked transactions and bills before deleting this wallet.',
      );
      return;
    }
    if (collection == 'goals' &&
        _rows('contributions').any((t) => _s(t, 'goalId') == id)) {
      _snack('Remove recorded contributions before deleting this goal.');
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this record?'),
        content: Text(_s(row, 'name', 'This contribution')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await ledger.remove(collection, id);
    } catch (_) {
      _snack('Could not delete that record. Try again.');
    }
  }

  Future<void> _edit(
    String collection, {
    MoneyRow? previous,
    MoneyRow? goal,
  }) async {
    final wallets = _rows('wallets');
    if (collection == 'recurring' && wallets.isEmpty) {
      _snack('Add a wallet first so bills have a payment account.');
      setState(() => _tab = 0);
      return;
    }
    final categoryNames = {
      ..._categories,
      ..._rows('categories')
          .map((r) => _s(r, 'name'))
          .where((name) => name.isNotEmpty),
    }.toList();
    final result = await showDialog<MoneyRow>(
      context: context,
      builder: (context) => _MoneyForm(
        collection: collection,
        row: previous,
        goal: goal,
        wallets: wallets,
        categories: categoryNames,
      ),
    );
    if (result == null || !mounted) return;
    // Currency edits on established records would reinterpret stored amounts.
    if (collection == 'wallets' &&
        previous != null &&
        previous['currency'] != result['currency'] &&
        (_transactions.any(
              (t) =>
                  t['walletId'] == previous['id'] ||
                  t['toWalletId'] == previous['id'],
            ) ||
            _rows('recurring').any((t) => t['walletId'] == previous['id']))) {
      _snack('Cannot change the currency of a wallet with linked activity.');
      return;
    }
    if (collection == 'goals' &&
        previous != null &&
        previous['currency'] != result['currency'] &&
        _rows('contributions').any((t) => t['goalId'] == previous['id'])) {
      _snack('Cannot change a goal’s currency after recording contributions.');
      return;
    }
    try {
      await ledger.upsert(collection, result);
    } catch (e) {
      _snack(e.toString().replaceFirst('FormatException: ', ''));
    }
  }

  Future<void> _pay(MoneyRow bill, DateTime due) async {
    final id = recurringTransactionId(bill, due);
    if (!_busyBills.add(id)) return;
    try {
      final walletId = _s(bill, 'walletId');
      final wallet = _rows('wallets')
          .where((w) => w['id'] == walletId)
          .firstOrNull;
      if (wallet == null) {
        _snack('Choose an available wallet before marking this paid.');
        return;
      }
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Record a bill payment?'),
          content: Text(
            '${formatMoney(_i(bill, 'amountMinor'), _s(wallet, 'currency', 'INR'))} from ${_s(wallet, 'name')}\nDue ${_key(due)}. This only records an expense. It does not send money.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Record payment'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted || _transactions.any((t) => t['id'] == id))
        return;
      final currentWallet = _rows('wallets')
          .where((w) => w['id'] == walletId)
          .firstOrNull;
      if (currentWallet == null ||
          currentWallet['currency'] != wallet['currency']) {
        _snack(
          'This wallet changed. Reopen the bill before recording the expense.',
        );
        return;
      }
      await ledger.upsert('transactions', {
        'id': id,
        'title': _s(bill, 'name'),
        'type': 'expense',
        'amountMinor': _i(bill, 'amountMinor'),
        'currency': _s(wallet, 'currency', 'INR'),
        'walletId': walletId,
        'category': _s(bill, 'category', 'Bills and utilities'),
        'method': _s(bill, 'method', 'Other'),
        'date': DateTime.now().toIso8601String(),
        'note': 'Recurring bill due ${_key(due)}',
        'recurring': true,
      });
      _snack('Payment recorded.');
    } catch (_) {
      _snack('Could not record that payment. Try again.');
    } finally {
      _busyBills.remove(id);
    }
  }

  Widget _menu(String collection, MoneyRow row) => PopupMenuButton<String>(
    tooltip: 'Manage ${_s(row, 'name')}',
    onSelected: (v) async {
      if (v == 'edit') await _edit(collection, previous: row);
      if (v == 'delete') await _delete(collection, row);
      if (v == 'pause') {
        try {
          await ledger.upsert(collection, {
            ...row,
            'paused': row['paused'] != true,
          });
        } catch (_) {
          _snack('Could not update this schedule.');
        }
      }
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'edit', child: Text('Edit')),
      if (collection == 'recurring')
        PopupMenuItem(
          value: 'pause',
          child: Text(
            row['paused'] == true ? 'Resume schedule' : 'Pause schedule',
          ),
        ),
      const PopupMenuItem(value: 'delete', child: Text('Delete')),
    ],
  );

  Widget _card(
    String collection,
    MoneyRow row,
    IconData icon,
    String subtitle,
    List<Widget> body, {
    VoidCallback? onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            onTap: onTap,
            leading: CircleAvatar(
              backgroundColor: cs.primaryContainer,
              foregroundColor: cs.onPrimaryContainer,
              child: Icon(icon),
            ),
            title: Text(_s(row, 'name')),
            subtitle: Text(subtitle),
            trailing: _menu(collection, row),
          ),
          if (body.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: body,
              ),
            ),
        ],
      ),
    );
  }

  Widget _progress(int numerator, int denominator, {bool danger = false}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: LinearProgressIndicator(
          minHeight: 8,
          value: denominator <= 0
              ? 0
              : (numerator / denominator).clamp(0.0, 1.0),
          color: danger ? cs.error : cs.primary,
        ),
      ),
    );
  }

  void _walletHistory(MoneyRow wallet) {
    final rows = _transactions
        .where(
          (t) =>
              t['walletId'] == wallet['id'] || t['toWalletId'] == wallet['id'],
        )
        .toList();
    rows.sort((a, b) => _s(b, 'date').compareTo(_s(a, 'date')));
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            Text(
              _s(wallet, 'name'),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text('Wallet activity • ${rows.length} records'),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text('No transactions yet.'),
              ),
            for (final t in rows)
              ListTile(
                title: Text(_s(t, 'title')),
                subtitle: Text(
                  '${_s(t, 'type')} • ${_displayDate(_date(t, 'date'))}',
                ),
                trailing: Text(
                  formatMoney(_i(t, 'amountMinor'), _s(t, 'currency', 'INR')),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _wallet(MoneyRow wallet) => _card(
    'wallets',
    wallet,
    Icons.wallet_outlined,
    '${_s(wallet, 'walletType', 'Other')} · ${_s(wallet, 'currency', 'INR')}',
    [
      Text(
        formatMoney(
          walletBalanceMinor(wallet, _transactions),
          _s(wallet, 'currency', 'INR'),
        ),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const Text('Tap to see wallet history'),
    ],
    onTap: () => _walletHistory(wallet),
  );

  Widget _budget(MoneyRow row) {
    final now = DateTime.now();
    final currency = _s(row, 'currency', 'INR');
    final spent = spendingForBudget(row, _transactions, now);
    final limit = availableBudget(row, _transactions, now);
    final remaining = limit - spent;
    final percent = limit == 0 ? 0 : (100 * spent ~/ limit);
    final threshold = (_i(row, 'alert') == 0 ? 100 : _i(row, 'alert'));
    final eligible = _s(row, 'period') != 'Custom';
    final previous = spendingForBudget(row, _transactions, now, offset: -1);
    final range = budgetRange(row, now);
    final details = range == null
        ? ''
        : ' · ${_key(range.$1)} to ${_key(DateTime(range.$2.year, range.$2.month, range.$2.day - 1))}';
    return _card(
      'budgets',
      row,
      Icons.donut_large_outlined,
      '${_s(row, 'period', 'Monthly')} · ${_s(row, 'category', 'All categories')}$details',
      [
        Text(
          '${formatMoney(spent, currency)} of ${formatMoney(limit, currency)} · $percent% used',
        ),
        _progress(spent, limit, danger: spent > limit),
        Text(
          remaining < 0
              ? '${formatMoney(-remaining, currency)} over budget'
              : '${formatMoney(remaining, currency)} remaining',
        ),
        if (percent >= threshold)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              'Budget alert: reached $threshold%.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (eligible)
          Text('Previous period: ${formatMoney(previous, currency)} spent'),
        if (row['rollover'] == true && eligible)
          const Text(
            'Includes eligible unused budget from the previous period.',
          ),
      ],
    );
  }

  Widget _goal(MoneyRow goal) {
    final currency = _s(goal, 'currency', 'INR');
    final target = _i(goal, 'targetMinor');
    final contributions = _rows('contributions')
        .where((c) => c['goalId'] == goal['id'] && c['currency'] == currency)
        .toList();
    final saved = ledger.goalSavedMinor(_s(goal, 'id'));
    final deadline = _date(goal, 'deadline');
    final today = DateTime.now();
    final months = deadline == null
        ? 0
        : math.max(
            1,
            (deadline.year - today.year) * 12 +
                deadline.month -
                today.month +
                1,
          );
    final monthly = months == 0 || target <= saved
        ? 0
        : ((target - saved + months - 1) ~/ months);
    return _card(
      'goals',
      goal,
      Icons.flag_outlined,
      'Target date: ${_displayDate(deadline)}',
      [
        Text(
          '${formatMoney(saved, currency)} saved of ${formatMoney(target, currency)}',
        ),
        _progress(saved, target),
        if (saved >= target) const Text('Goal reached!'),
        if (monthly > 0 && deadline!.isBefore(_day(today)))
          const Text(
            'Target date has passed. Edit this goal to set a new date.',
          ),
        if (monthly > 0 && !deadline!.isBefore(_day(today)))
          Text(
            'Suggested allocation: ${formatMoney(monthly, currency)} per month',
          ),
        TextButton.icon(
          onPressed: () => _edit('contributions', goal: goal),
          icon: const Icon(Icons.add),
          label: const Text('Add contribution'),
        ),
        if (contributions.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Contribution history'),
            children: [
              for (final c in contributions)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(formatMoney(_i(c, 'amountMinor'), currency)),
                  subtitle: Text(_displayDate(_date(c, 'date'))),
                  leading: IconButton(
                    tooltip: 'Edit contribution',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () =>
                        _edit('contributions', previous: c, goal: goal),
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove contribution',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete('contributions', c),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _bill(MoneyRow bill) {
    final due = nextOccurrence(bill, _transactions);
    final paused = bill['paused'] == true;
    final currency = _s(bill, 'currency', 'INR');
    final cadence = _s(bill, 'cadence', 'Monthly');
    final runs = switch (cadence) {
      'Daily' => 365,
      'Weekly' => 52,
      'Yearly' => 1,
      _ => 12,
    };
    final overdue = due != null && due.isBefore(_day(DateTime.now()));
    return _card(
      'recurring',
      bill,
      Icons.event_repeat_outlined,
      '$cadence · ${paused ? 'Paused' : '${overdue ? 'Overdue' : 'Next due'}: ${_displayDate(due)}'}',
      [
        Text(
          '${formatMoney(_i(bill, 'amountMinor'), currency)} per occurrence',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          'Estimated annual cost: ${formatMoney(_i(bill, 'amountMinor') * runs, currency)}',
        ),
        if (due != null && !paused)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              onPressed: () => _pay(bill, due),
              icon: const Icon(Icons.check),
              label: const Text('Mark paid'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ledger,
    builder: (context, _) {
      const collections = ['wallets', 'budgets', 'goals', 'recurring'];
      final collection = collections[_tab];
      final rows = _rows(collection);
      final description = switch (_tab) {
        0 => 'Track manually managed accounts. Transfers only move money between wallets.',
        1 => 'Set limits by period and category. Alerts on this screen use recorded expenses.',
        2 => 'Set aside money for a goal. Allocations do not move money between accounts.',
        _ => 'Upcoming bills and subscriptions. A payment is added only when you mark it paid.',
      };
      final title = switch (_tab) {
        0 => 'Add wallet',
        1 => 'Add budget',
        2 => 'Add savings goal',
        _ => 'Add recurring bill',
      };
      return Scaffold(
        appBar: AppBar(title: const Text('Money tools')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _edit(collection),
          icon: const Icon(Icons.add),
          label: Text(title),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 3,
                children: [
                  for (var i = 0; i < _panels.length; i++)
                    ChoiceChip(
                      label: Text(_panels[i]),
                      avatar: Icon(_icons[i], size: 17),
                      selected: i == _tab,
                      onSelected: (_) => setState(() => _tab = i),
                    ),
                ],
              ),
              const SizedBox(height: 15),
              Text(
                _panels[_tab],
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 5),
              Text(description, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 18),
              if (_tab == 0 && rows.isNotEmpty) ...[
                for (final entry in _walletTotals(rows).entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      '${entry.key} · ${formatMoney(entry.value, entry.key)} total balance',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
              ],
              if (rows.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      children: [
                        Icon(
                          _icons[_tab],
                          size: 35,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(height: 10),
                        Text('No ${_panels[_tab].toLowerCase()} yet.'),
                        TextButton(
                          onPressed: () => _edit(collection),
                          child: Text(title),
                        ),
                      ],
                    ),
                  ),
                ),
              for (final row in rows)
                switch (_tab) {
                  0 => _wallet(row),
                  1 => _budget(row),
                  2 => _goal(row),
                  _ => _bill(row),
                },
            ],
          ),
        ),
      );
    },
  );
  Map<String, int> _walletTotals(List<MoneyRow> wallets) {
    final totals = <String, int>{};
    for (final w in wallets) {
      final currency = _s(w, 'currency', 'INR');
      totals.update(
        currency,
        (x) => x + walletBalanceMinor(w, _transactions),
        ifAbsent: () => walletBalanceMinor(w, _transactions),
      );
    }
    return totals;
  }
}

class _MoneyForm extends StatefulWidget {
  const _MoneyForm({
    required this.collection,
    required this.wallets,
    required this.categories,
    this.row,
    this.goal,
  });
  final String collection;
  final List<MoneyRow> wallets;
  final List<String> categories;
  final MoneyRow? row;
  final MoneyRow? goal;
  @override
  State<_MoneyForm> createState() => _MoneyFormState();
}

class _MoneyFormState extends State<_MoneyForm> {
  final _form = GlobalKey<FormState>();
  late final MoneyRow row = widget.row ?? {};
  late final name = TextEditingController(text: _s(row, 'name'));
  late final amount = TextEditingController(
    text: widget.row == null ? '' : _minorInput(_i(row, amountKey)),
  );
  late String currency = _s(widget.goal ?? row, 'currency', 'INR');
  late String walletType = _s(row, 'walletType', 'Cash');
  late String period = _s(row, 'period', 'Monthly');
  late String cadence = _s(row, 'cadence', 'Monthly');
  late String category = _s(
    row,
    'category',
    isBudget ? 'All categories' : 'Bills and utilities',
  );
  late String method = _s(row, 'method', 'UPI');
  late String walletId = _s(
    row,
    'walletId',
    widget.wallets.isEmpty ? '' : _s(widget.wallets.first, 'id'),
  );
  late bool rollover = row['rollover'] == true;
  late int alert = const [50, 75, 90, 100].contains(_i(row, 'alert'))
      ? _i(row, 'alert')
      : 75;
  late DateTime start = _date(row, 'start') ?? _day(DateTime.now());
  late DateTime end =
      _date(row, 'end') ?? _day(DateTime.now().add(const Duration(days: 30)));
  late DateTime deadline =
      _date(row, 'deadline') ??
      _day(DateTime.now().add(const Duration(days: 90)));
  late DateTime contributionDate = _date(row, 'date') ?? _day(DateTime.now());
  bool get isWallet => widget.collection == 'wallets';
  bool get isBudget => widget.collection == 'budgets';
  bool get isGoal => widget.collection == 'goals';
  bool get isBill => widget.collection == 'recurring';
  bool get isContribution => widget.collection == 'contributions';
  String get amountKey => isWallet
      ? 'openingMinor'
      : isBudget
      ? 'limitMinor'
      : isGoal
      ? 'targetMinor'
      : 'amountMinor';
  String get amountCurrency => isBill
      ? _s(
          widget.wallets.where((w) => w['id'] == walletId).firstOrNull ?? row,
          'currency',
          'INR',
        )
      : currency;

  String _minorInput(int minor) {
    final decimals = currencyDecimals(
      _s(widget.goal ?? row, 'currency', 'INR'),
    );
    final factor = math.pow(10, decimals).toInt();
    final value = minor.abs();
    final fraction = decimals == 0
        ? ''
        : '.${(value % factor).toString().padLeft(decimals, '0')}';
    return '${minor < 0 ? '-' : ''}${value ~/ factor}$fraction';
  }

  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  int? _readAmount(String raw) {
    final value = raw.trim();
    if (value.isEmpty && isWallet) return 0;
    try {
      final number = parseMinor(value, currency: amountCurrency);
      if (!isWallet && number <= 0) return null;
      if (number.abs() > 9000000000000) return null;
      return number;
    } catch (_) {
      return null;
    }
  }

  Widget _choice<T>(
    String label,
    T value,
    List<T> choices,
    ValueChanged<T> onChanged, {
    String Function(T)? display,
  }) {
    final options = {...choices, value};
    return DropdownButtonFormField<T>(
      key: ValueKey((label, value)),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final option in options)
          DropdownMenuItem<T>(
            value: option,
            child: Text(
              display?.call(option) ?? '$option',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) setState(() => onChanged(v));
      },
    );
  }

  Widget _dateField(
    String label,
    DateTime value,
    ValueChanged<DateTime> changed,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.calendar_today_outlined),
    title: Text(label),
    subtitle: Text(_key(value)),
    onTap: () async {
      final d = await showDatePicker(
        context: context,
        initialDate: value,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200),
      );
      if (d != null && mounted) setState(() => changed(d));
    },
  );

  void _save() {
    if (!_form.currentState!.validate()) return;
    if (isBudget && period == 'Custom' && end.isBefore(start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('End date must be on or after start date.'),
        ),
      );
      return;
    }
    final wallet = widget.wallets.where((w) => w['id'] == walletId).firstOrNull;
    if (isBill && wallet == null) return;
    Navigator.pop(context, <String, dynamic>{
      ...row,
      if (!isContribution) 'name': name.text.trim(),
      amountKey: _readAmount(amount.text)!,
      'currency': isBill ? _s(wallet!, 'currency', 'INR') : currency,
      if (isWallet) 'walletType': walletType,
      if (isBudget || isBill) 'category': category,
      if (isBudget) ...{
        'period': period,
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
        'rollover': period != 'Custom' && rollover,
        'alert': alert,
        'createdAt': row['createdAt'] ?? DateTime.now().toIso8601String(),
      },
      if (isGoal) 'deadline': deadline.toIso8601String(),
      if (isContribution) ...{
        'goalId': widget.goal!['id'],
        'date': contributionDate.toIso8601String(),
      },
      if (isBill) ...{
        'walletId': walletId,
        'method': method,
        'start': start.toIso8601String(),
        'cadence': cadence,
        'paused': row['paused'] == true,
      },
    });
  }

  @override
  Widget build(BuildContext context) {
    final noun = isWallet
        ? 'wallet'
        : isBudget
        ? 'budget'
        : isGoal
        ? 'goal'
        : isBill
        ? 'recurring bill'
        : 'contribution';
    return AlertDialog(
      title: Text('${widget.row == null ? 'Add' : 'Edit'} $noun'),
      content: Form(
        key: _form,
        child: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!isContribution) ...[
                  TextFormField(
                    controller: name,
                    maxLength: 80,
                    decoration: const InputDecoration(labelText: 'Name'),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Enter a name' : null,
                  ),
                  const SizedBox(height: 8),
                ],
                if (!isBill && !isContribution) ...[
                  _choice(
                    'Currency',
                    currency,
                    _currencies,
                    (v) => currency = v,
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: amount,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: true,
                    signed: isWallet,
                  ),
                  decoration: InputDecoration(
                    labelText: isWallet
                        ? 'Opening balance'
                        : isBudget
                        ? 'Budget limit'
                        : isGoal
                        ? 'Target amount'
                        : 'Amount',
                  ),
                  validator: (v) => _readAmount(v ?? '') == null
                      ? 'Enter a valid \$amountCurrency amount'
                      : null,
                ),
                if (isWallet) ...[
                  const SizedBox(height: 12),
                  _choice(
                    'Account type',
                    walletType,
                    _walletTypes,
                    (v) => walletType = v,
                  ),
                ],
                if (isBudget) ...[
                  const SizedBox(height: 12),
                  _choice('Period', period, [
                    'Weekly',
                    'Monthly',
                    'Custom',
                  ], (v) => period = v),
                  const SizedBox(height: 12),
                  _choice('Category', category, [
                    'All categories',
                    ...widget.categories,
                  ], (v) => category = v),
                  const SizedBox(height: 12),
                  _choice(
                    'Alert at',
                    alert,
                    [50, 75, 90, 100],
                    (v) => alert = v,
                    display: (v) => '$v%',
                  ),
                  if (period == 'Custom') ...[
                    _dateField('Starts', start, (v) => start = v),
                    _dateField('Ends', end, (v) => end = v),
                  ],
                  if (period != 'Custom')
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Carry over unused budget'),
                      value: rollover,
                      onChanged: (v) => setState(() => rollover = v),
                    ),
                ],
                if (isGoal)
                  _dateField('Target date', deadline, (v) => deadline = v),
                if (isContribution)
                  _dateField(
                    'Contribution date',
                    contributionDate,
                    (v) => contributionDate = v,
                  ),
                if (isBill) ...[
                  const SizedBox(height: 12),
                  _choice(
                    'Wallet',
                    walletId,
                    widget.wallets.map((w) => _s(w, 'id')).toList(),
                    (v) => walletId = v,
                    display: (id) =>
                        widget.wallets
                            .where((w) => w['id'] == id)
                            .map(
                              (w) =>
                                  '${_s(w, 'name')} · ${_s(w, 'currency', 'INR')}',
                            )
                            .firstOrNull ??
                        'Unavailable wallet',
                  ),
                  const SizedBox(height: 12),
                  _choice(
                    'Payment method',
                    method,
                    _payments,
                    (v) => method = v,
                  ),
                  const SizedBox(height: 12),
                  _choice(
                    'Category',
                    category,
                    widget.categories,
                    (v) => category = v,
                  ),
                  const SizedBox(height: 12),
                  _choice('Repeat', cadence, [
                    'Daily',
                    'Weekly',
                    'Monthly',
                    'Yearly',
                  ], (v) => cadence = v),
                  _dateField('First due date', start, (v) => start = v),
                  if (widget.row != null)
                    const Text(
                      'Changing the schedule does not change previously recorded payments.',
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
