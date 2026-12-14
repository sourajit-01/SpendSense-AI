import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ledger.dart';

/// Local dates are bucketed on-device. End date is exclusive and currencies are
/// never converted or combined.
class LedgerPeriod {
  const LedgerPeriod(this.start, this.end);
  final DateTime start;
  final DateTime end;

  bool contains(DateTime date) {
    final local = date.toLocal();
    return !local.isBefore(start) && local.isBefore(end);
  }

  static LedgerPeriod month(DateTime anchor, [int offset = 0]) => LedgerPeriod(
    DateTime(anchor.year, anchor.month + offset),
    DateTime(anchor.year, anchor.month + offset + 1),
  );
}

DateTime? spendDate(Map<String, dynamic> row) =>
    DateTime.tryParse(row['date']?.toString() ?? '')?.toLocal();

int spendAmount(Map<String, dynamic> row) =>
    row['amountMinor'] is int && (row['amountMinor'] as int) > 0
    ? row['amountMinor'] as int
    : 0;

List<String> reportCurrencies(Ledger ledger) {
  final choices = <String>{'INR'};
  for (final row in [
    ...ledger.rows('transactions'),
    ...ledger.rows('wallets'),
  ]) {
    final value = row['currency'];
    if (value is String && RegExp(r'^[A-Z]{3}$').hasMatch(value)) {
      choices.add(value);
    }
  }
  return choices.toList()..sort();
}

List<Map<String, dynamic>> reportTransactions(
  Ledger ledger,
  String currency,
  LedgerPeriod? period,
) => ledger.rows('transactions').where((row) {
  final date = spendDate(row);
  return date != null &&
      row['currency'] == currency &&
      (period == null || period.contains(date));
}).toList()..sort((a, b) => spendDate(b)!.compareTo(spendDate(a)!));

class SpendSummary {
  SpendSummary(Iterable<Map<String, dynamic>> records) {
    for (final row in records) {
      final amount = spendAmount(row);
      switch (row['type']) {
        case 'income':
          income += amount;
        case 'expense':
          expenses += amount;
          _add(categories, row['category'], amount, 'Uncategorized');
          _add(methods, row['method'], amount, 'Other');
          _add(wallets, row['walletId'], amount, 'Unknown wallet');
      }
    }
  }
  int income = 0;
  int expenses = 0;
  final categories = <String, int>{};
  final methods = <String, int>{};
  final wallets = <String, int>{};
  int get net => income - expenses;

  static void _add(
    Map<String, int> values,
    dynamic key,
    int amount,
    String fallback,
  ) {
    final name = key?.toString().trim() ?? '';
    values.update(
      name.isEmpty ? fallback : name,
      (current) => current + amount,
      ifAbsent: () => amount,
    );
  }

  static List<MapEntry<String, int>> ordered(Map<String, int> values) =>
      values.entries.toList()..sort((a, b) {
        final amount = b.value.compareTo(a.value);
        return amount != 0 ? amount : a.key.compareTo(b.key);
      });
}

class SpendForecast {
  const SpendForecast(this.monthlyMinor, this.byCategory);
  final int monthlyMinor;
  final Map<String, int> byCategory;

  /// The current (partial) month is never used as input. A month with no
  /// expense records is considered missing data, not a confirmed zero.
  static SpendForecast? fromRows(
    List<Map<String, dynamic>> selectedCurrencyRows,
    DateTime now,
  ) {
    final monthly = <SpendSummary>[];
    for (var i = -3; i < 0; i++) {
      final period = LedgerPeriod.month(now, i);
      final sample = selectedCurrencyRows.where((row) {
        final date = spendDate(row);
        return date != null && period.contains(date);
      });
      final summary = SpendSummary(sample);
      if (summary.expenses <= 0) return null;
      monthly.add(summary);
    }
    final totals = <String, int>{};
    for (final sample in monthly) {
      for (final e in sample.categories.entries) {
        totals.update(
          e.key,
          (value) => value + e.value,
          ifAbsent: () => e.value,
        );
      }
    }
    return SpendForecast(
      (monthly.fold(0, (sum, sample) => sum + sample.expenses) / 3).round(),
      totals.map((key, value) => MapEntry(key, (value / 3).round())),
    );
  }
}

class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({super.key, required this.ledger});
  final Ledger ledger;
  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  String currency = 'INR';
  String periodId = 'month';
  DateTimeRange? custom;
  late final DateTime now = DateTime.now();

  LedgerPeriod get period => switch (periodId) {
    'previous' => LedgerPeriod.month(now, -1),
    'year' => LedgerPeriod(DateTime(now.year), DateTime(now.year + 1)),
    'three' => LedgerPeriod(
      DateTime(now.year, now.month - 2),
      DateTime(now.year, now.month + 1),
    ),
    'custom' when custom != null => LedgerPeriod(
      custom!.start,
      DateTime(custom!.end.year, custom!.end.month, custom!.end.day + 1),
    ),
    _ => LedgerPeriod.month(now),
  };

  Future<void> choosePeriod(String? selection) async {
    if (selection == null) return;
    if (selection == 'custom') {
      final result = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(now.year + 10),
        initialDateRange: custom,
      );
      if (!mounted || result == null) return;
      setState(() {
        custom = result;
        periodId = selection;
      });
    } else {
      setState(() => periodId = selection);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.ledger,
    builder: (context, _) {
      final all = reportTransactions(widget.ledger, currency, null);
      final rows = reportTransactions(widget.ledger, currency, period);
      final summary = SpendSummary(rows);
      final days =
          DateTime.utc(period.end.year, period.end.month, period.end.day)
              .difference(
                DateTime.utc(
                  period.start.year,
                  period.start.month,
                  period.start.day,
                ),
              )
              .inDays;
      final walletNames = {
        for (final row in widget.ledger.rows('wallets'))
          row['id']?.toString() ?? '': row['name']?.toString() ?? 'Wallet',
      };
      final walletSpending = <String, int>{};
      for (final e in summary.wallets.entries) {
        final name = walletNames[e.key] ?? 'Unknown wallet';
        walletSpending.update(
          name,
          (value) => value + e.value,
          ifAbsent: () => e.value,
        );
      }
      final latest = SpendSummary(
        all.where((row) => LedgerPeriod.month(now).contains(spendDate(row)!)),
      );
      final previous = SpendSummary(
        all.where(
          (row) => LedgerPeriod.month(now, -1).contains(spendDate(row)!),
        ),
      );
      final forecast = SpendForecast.fromRows(all, now);
      final colors = Theme.of(context).colorScheme;
      return SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
          children: [
            Text(
              'Analytics',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 5),
            Text(
              'Know where your money went.',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              key: ValueKey(periodId),
              initialValue: periodId,
              decoration: const InputDecoration(labelText: 'Report period'),
              items: const [
                DropdownMenuItem(value: 'month', child: Text('This month')),
                DropdownMenuItem(value: 'previous', child: Text('Last month')),
                DropdownMenuItem(value: 'three', child: Text('Last 3 months')),
                DropdownMenuItem(value: 'year', child: Text('This year')),
                DropdownMenuItem(value: 'custom', child: Text('Custom range')),
              ],
              onChanged: choosePeriod,
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey(currency),
              initialValue: currency,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: [
                for (final c in {...reportCurrencies(widget.ledger), currency})
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (value) {
                if (value != null) setState(() => currency = value);
              },
            ),
            const SizedBox(height: 18),
            _Section(
              title: 'Money in & out',
              children: [
                if (rows.isEmpty)
                  const Text('No transactions for this period and currency.'),
                _ValueLine('Income', formatMoney(summary.income, currency)),
                _ValueLine('Expenses', formatMoney(summary.expenses, currency)),
                _ValueLine('Net cash flow', formatMoney(summary.net, currency)),
                if (summary.income > 0)
                  _ValueLine(
                    'Net as a share of income',
                    '${(100 * summary.net / summary.income).toStringAsFixed(1)}%',
                  ),
                if (days > 0 && rows.isNotEmpty)
                  _ValueLine(
                    'Average expense per day',
                    formatMoney((summary.expenses / days).round(), currency),
                  ),
                const SizedBox(height: 4),
                Text(
                  'Wallet transfers are excluded from income and expenses.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (all.isNotEmpty) ...[
              _HistoryChart(rows: all, now: now, currency: currency),
              const SizedBox(height: 12),
              _Section(
                title: 'This month vs last month',
                children: [
                  _ValueLine(
                    'This month',
                    formatMoney(latest.expenses, currency),
                  ),
                  _ValueLine(
                    'Last month',
                    formatMoney(previous.expenses, currency),
                  ),
                  _ValueLine(
                    'Difference so far',
                    formatMoney(latest.expenses - previous.expenses, currency),
                  ),
                  const Text('This month may be incomplete.'),
                ],
              ),
              const SizedBox(height: 12),
            ],
            _Breakdown(
              title: 'Spending categories',
              values: summary.categories,
              total: summary.expenses,
              currency: currency,
              color: colors.tertiary,
            ),
            const SizedBox(height: 12),
            _Breakdown(
              title: 'Payment methods',
              values: summary.methods,
              total: summary.expenses,
              currency: currency,
              color: colors.primary,
            ),
            const SizedBox(height: 12),
            _Breakdown(
              title: 'Wallet spending',
              values: walletSpending,
              total: summary.expenses,
              currency: currency,
              color: colors.secondary,
            ),
            const SizedBox(height: 12),
            _Section(
              title: 'Spending forecast',
              children: [
                if (forecast == null)
                  const Text(
                    'Log expenses in each of the last three completed months '
                    'to see an estimate.',
                  )
                else ...[
                  _ValueLine(
                    'Estimated monthly expenses',
                    formatMoney(forecast.monthlyMinor, currency),
                  ),
                  for (final e in SpendSummary.ordered(
                    forecast.byCategory,
                  ).take(5))
                    _ValueLine(e.key, formatMoney(e.value, currency)),
                  const SizedBox(height: 7),
                  const Text(
                    'Estimate only: average of your last three completed '
                    'months. It does not account for changes in bills or income.',
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _HistoryChart extends StatelessWidget {
  const _HistoryChart({
    required this.rows,
    required this.now,
    required this.currency,
  });
  final List<Map<String, dynamic>> rows;
  final DateTime now;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final local = MaterialLocalizations.of(context);
    final periods = [for (var i = -5; i <= 0; i++) LedgerPeriod.month(now, i)];
    final samples = [
      for (final p in periods)
        SpendSummary(rows.where((row) => p.contains(spendDate(row)!))),
    ];
    final max = samples.fold(
      0,
      (int best, summary) =>
          math.max(best, math.max(summary.income, summary.expenses)),
    );
    final chart = max == 0
        ? const Text('No income or expenses in the last six months.')
        : AspectRatio(
            aspectRatio: 1.85,
            child: BarChart(
              BarChartData(
                maxY: max * 1.08,
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (group, _, rod, index) => BarTooltipItem(
                      '${index == 0 ? 'Income' : 'Expenses'}\n'
                      '${formatMoney(rod.toY.round(), currency)}',
                      TextStyle(color: colors.onInverseSurface),
                    ),
                    getTooltipColor: (_) => colors.inverseSurface,
                  ),
                ),
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  leftTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 25,
                      getTitlesWidget: (value, _) {
                        final i = value.round();
                        if (i < 0 || i >= periods.length)
                          return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 7),
                          child: Text(
                            local
                                .formatMonthYear(periods[i].start)
                                .split(' ')
                                .first
                                .characters
                                .take(3)
                                .toString(),
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < samples.length; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 3,
                      barRods: [
                        BarChartRodData(
                          toY: samples[i].income.toDouble(),
                          color: colors.primary,
                          width: 8,
                        ),
                        BarChartRodData(
                          toY: samples[i].expenses.toDouble(),
                          color: colors.tertiary,
                          width: 8,
                        ),
                      ],
                    ),
                ],
              ),
              duration: Duration.zero,
            ),
          );
    return _Section(
      title: 'Six-month trend',
      children: [
        Wrap(
          spacing: 14,
          children: [
            _Legend('Income', colors.primary),
            _Legend('Expenses', colors.tertiary),
          ],
        ),
        const SizedBox(height: 12),
        chart,
        const Text(
          'Tap a bar for the amount. The current month may be incomplete.',
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.color);
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 10, color: color),
      const SizedBox(width: 6),
      Text(label),
    ],
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 11),
          ...children,
        ],
      ),
    ),
  );
}

class _ValueLine extends StatelessWidget {
  const _ValueLine(this.name, this.value);
  final String name;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(name)),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({
    required this.title,
    required this.values,
    required this.total,
    required this.currency,
    required this.color,
  });
  final String title;
  final Map<String, int> values;
  final int total;
  final String currency;
  final Color color;

  @override
  Widget build(BuildContext context) => _Section(
    title: title,
    children: [
      if (values.isEmpty) const Text('No expense data for this period.'),
      for (final e in SpendSummary.ordered(values)) ...[
        _ValueLine(e.key, formatMoney(e.value, currency)),
        LinearProgressIndicator(
          value: total == 0 ? 0 : (e.value / total).clamp(0.0, 1.0),
          color: color,
          borderRadius: BorderRadius.circular(4),
          minHeight: 5,
        ),
        const SizedBox(height: 8),
      ],
    ],
  );
}
