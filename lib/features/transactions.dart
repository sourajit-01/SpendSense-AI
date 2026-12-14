import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../core/ledger.dart';

const spendCategories = [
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
  'Salary',
  'Other',
];
const paymentMethods = [
  'Cash',
  'UPI',
  'Debit card',
  'Credit card',
  'Bank transfer',
  'Digital wallet',
  'Other',
];
const _types = ['expense', 'income', 'transfer'];
const _maxReceiptBytes = 8 * 1024 * 1024;
int _receiptCounter = 0;

String _label(String name) =>
    name.isEmpty ? '' : name.substring(0, 1).toUpperCase() + name.substring(1);
String _dateLabel(String? value) {
  final date = DateTime.tryParse(value ?? '')?.toLocal();
  if (date == null) return 'No date';
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}

String _currency(Map<String, dynamic> row) =>
    row['currency'] as String? ?? 'INR';

// Only remove files issued by this module, never an arbitrary stored path.
Future<void> _removeManagedReceipt(Object? path) async {
  if (path is! String || path.isEmpty) return;
  try {
    final root = await getApplicationSupportDirectory();
    final prefix = '${root.path}/receipts/';
    if (!path.startsWith(prefix)) return;
    final name = path.substring(prefix.length);
    if (!RegExp(r'^receipt-[0-9]+-[0-9]+\.(jpg|png)$').hasMatch(name)) return;
    final file = File(path);
    if (await file.exists()) await file.delete();
  } catch (_) {
    // A metadata change remains valid if a cached file is already inaccessible.
  }
}

Future<void> showTransactionEditor(
  BuildContext context,
  Ledger ledger, {
  Map<String, dynamic>? existing,
  Future<String?> Function()? recognizeVoice,
}) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _TransactionEditor(
        ledger: ledger,
        existing: existing,
        recognizeVoice: recognizeVoice,
      ),
    ),
  );
}

class TransactionsPage extends StatefulWidget {
  const TransactionsPage({super.key, required this.ledger});
  final Ledger ledger;

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage> {
  String _search = '';
  String? _type;
  String? _category;
  String? _method;
  String? _currencyFilter;
  DateTimeRange? _period;
  bool _sortByAmount = false;

  Future<void> _filter() async {
    final rows = widget.ledger.rows('transactions');
    final categories = <String>{
      ...spendCategories,
      for (final r in rows)
        if (r['category'] is String) r['category'] as String,
    }.toList()..sort();
    final currencies = <String>{for (final r in rows) _currency(r)}.toList()
      ..sort();
    final result = await showModalBottomSheet<_FilterResult>(
      isScrollControlled: true,
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _FilterSheet(
        initial: (
          type: _type,
          category: _category,
          method: _method,
          currency: _currencyFilter,
          period: _period,
          byAmount: _sortByAmount,
        ),
        categories: categories,
        currencies: currencies,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _type = result.type;
      _category = result.category;
      _method = result.method;
      _currencyFilter = result.currency;
      _period = result.period;
      _sortByAmount = result.byAmount;
    });
  }

  List<Map<String, dynamic>> _filtered(List<Map<String, dynamic>> source) {
    final terms = _search.toLowerCase().trim().split(RegExp(r'\s+'));
    final result = source.where((row) {
      if (_type != null && row['type'] != _type) return false;
      if (_category != null && row['category'] != _category) return false;
      if (_method != null && row['method'] != _method) return false;
      if (_currencyFilter != null && _currency(row) != _currencyFilter)
        return false;
      final range = _period;
      if (range != null) {
        final date = DateTime.tryParse(row['date']?.toString() ?? '')
            ?.toLocal();
        if (date == null ||
            date.isBefore(range.start) ||
            !date.isBefore(
              DateTime(range.end.year, range.end.month, range.end.day + 1),
            )) {
          return false;
        }
      }
      final searchable = [
        row['title'],
        row['category'],
        row['method'],
        row['note'],
        row['tags'],
      ].join(' ').toLowerCase();
      return terms.every(searchable.contains);
    }).toList();
    int date(Map<String, dynamic> row) =>
        DateTime.tryParse(row['date']?.toString() ?? '')
            ?.millisecondsSinceEpoch ??
        0;
    result.sort((a, b) {
      if (_sortByAmount) {
        // Avoid ranking the numeric amounts of different currencies together.
        final bucket = _currency(a).compareTo(_currency(b));
        if (bucket != 0) return bucket;
        final amount = ((b['amountMinor'] as int?) ?? 0).compareTo(
          (a['amountMinor'] as int?) ?? 0,
        );
        if (amount != 0) return amount;
      }
      return date(b).compareTo(date(a));
    });
    return result;
  }

  Future<void> _delete(Map<String, dynamic> entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete transaction?'),
        content: Text(
          '“${entry['title']}” will no longer affect your balances.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.ledger.remove('transactions', entry['id'] as String);
      await _removeManagedReceipt(entry['receiptPath']);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not delete this transaction. Try again.'),
          ),
        );
    }
  }

  void _details(Map<String, dynamic> row, List<Map<String, dynamic>> wallets) {
    String name(String? id) =>
        wallets.where((w) => w['id'] == id).firstOrNull?['name']?.toString() ??
        'Wallet unavailable';
    final details = <(String, String)>[
      ('Type', _label(row['type']?.toString() ?? '')),
      ('Date', _dateLabel(row['date']?.toString())),
      ('Wallet', name(row['walletId'] as String?)),
      if (row['type'] == 'transfer')
        ('To wallet', name(row['toWalletId'] as String?)),
      if (row['category'] != null) ('Category', row['category'].toString()),
      if (row['method'] != null) ('Payment method', row['method'].toString()),
      if (row['note'] is String && (row['note'] as String).isNotEmpty)
        ('Notes', row['note'].toString()),
      if (row['tags'] is List && (row['tags'] as List).isNotEmpty)
        ('Tags', (row['tags'] as List).join(', ')),
      if (row['recurring'] == true) ('Recurring', 'Yes'),
    ];
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              row['title']?.toString() ?? 'Transaction',
              style: Theme.of(sheet).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              formatMoney(row['amountMinor'] as int? ?? 0, _currency(row)),
              style: Theme.of(sheet).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            for (final (label, value) in details)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(label),
                subtitle: Text(value),
              ),
            if (row['receiptPath'] is String)
              Image.file(
                File(row['receiptPath'] as String),
                height: 180,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Text('Receipt is not stored on this device.'),
              ),
            FilledButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit transaction'),
              onPressed: () {
                Navigator.pop(sheet);
                showTransactionEditor(context, widget.ledger, existing: row);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.ledger,
    builder: (context, _) {
      final theme = Theme.of(context);
      final all = widget.ledger.rows('transactions');
      final entries = _filtered(all);
      final wallets = widget.ledger.rows('wallets');
      final active = [
        if (_type != null) _label(_type!),
        if (_category != null) _category!,
        if (_method != null) _method!,
        if (_currencyFilter != null) _currencyFilter!,
        if (_period != null) 'Date range',
        if (_sortByAmount) 'Highest amount by currency',
      ];
      return Scaffold(
        appBar: AppBar(
          title: const Text('Transactions'),
          actions: [
            IconButton(
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'Filter transactions',
              onPressed: _filter,
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: TextField(
                onChanged: (value) => setState(() => _search = value),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search transactions',
                ),
              ),
            ),
            if (active.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 7,
                    runSpacing: 3,
                    children: [
                      for (final tag in active)
                        Chip(
                          label: Text(tag),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(26),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.receipt_long_outlined,
                              size: 46,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              all.isEmpty
                                  ? 'Nothing recorded yet'
                                  : 'No matching transactions',
                              style: theme.textTheme.titleLarge,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              all.isEmpty
                                  ? 'Add your first expense, income or wallet transfer.'
                                  : 'Adjust your search or filters.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                      itemCount: entries.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final tx = entries[index];
                        final kind = tx['type'];
                        final currency = _currency(tx);
                        final amount = formatMoney(
                          tx['amountMinor'] as int? ?? 0,
                          currency,
                        );
                        final text = kind == 'expense'
                            ? '−$amount'
                            : kind == 'income'
                            ? '+$amount'
                            : amount;
                        return Card(
                          margin: EdgeInsets.zero,
                          child: ListTile(
                            onTap: () => _details(tx, wallets),
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.primaryContainer,
                              child: Icon(switch (kind) {
                                'income' => Icons.arrow_downward_rounded,
                                'transfer' => Icons.swap_horiz_rounded,
                                _ => Icons.arrow_upward_rounded,
                              }, color: theme.colorScheme.onPrimaryContainer),
                            ),
                            title: Text(
                              tx['title']?.toString() ?? 'Transaction',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${tx['category'] ?? _label(kind?.toString() ?? '')} · ${_dateLabel(tx['date']?.toString())}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 94,
                                  ),
                                  child: Text(
                                    text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  tooltip: 'Transaction options',
                                  onSelected: (v) async {
                                    if (v == 'delete') return _delete(tx);
                                    final row = Map<String, dynamic>.from(tx);
                                    if (v == 'duplicate') {
                                      row.remove('id');
                                      row['date'] = DateTime.now()
                                          .toIso8601String();
                                      row.remove('receiptPath');
                                    }
                                    if (mounted)
                                      await showTransactionEditor(
                                        context,
                                        widget.ledger,
                                        existing: row,
                                      );
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Text('Edit'),
                                    ),
                                    PopupMenuItem(
                                      value: 'duplicate',
                                      child: Text('Duplicate'),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text('Delete'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'transaction-quick-add',
          onPressed: () => showTransactionEditor(context, widget.ledger),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add transaction'),
        ),
      );
    },
  );
}

typedef _FilterResult = ({
  String? type,
  String? category,
  String? method,
  String? currency,
  DateTimeRange? period,
  bool byAmount,
});

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.initial,
    required this.categories,
    required this.currencies,
  });
  final _FilterResult initial;
  final List<String> categories;
  final List<String> currencies;
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String? _type = widget.initial.type;
  late String? _category = widget.initial.category;
  late String? _method = widget.initial.method;
  late String? _currency = widget.initial.currency;
  late DateTimeRange? _period = widget.initial.period;
  late bool _amount = widget.initial.byAmount;

  @override
  Widget build(BuildContext context) {
    Widget dropdown(
      String name,
      String? current,
      List<String> values,
      ValueChanged<String?> select,
    ) => DropdownButtonFormField<String>(
      key: ValueKey((name, current)),
      initialValue: values.contains(current) ? current : '',
      isExpanded: true,
      decoration: InputDecoration(labelText: name),
      items: [
        const DropdownMenuItem(value: '', child: Text('All')),
        for (final value in values)
          DropdownMenuItem(value: value, child: Text(_label(value))),
      ],
      onChanged: (v) => select(v?.isEmpty == true ? null : v),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        2,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Filters', style: Theme.of(context).textTheme.titleLarge),
              TextButton(
                onPressed: () => setState(() {
                  _type = null;
                  _category = null;
                  _method = null;
                  _currency = null;
                  _period = null;
                  _amount = false;
                }),
                child: const Text('Clear'),
              ),
            ],
          ),
          dropdown(
            'Transaction type',
            _type,
            _types,
            (v) => setState(() => _type = v),
          ),
          const SizedBox(height: 10),
          dropdown(
            'Category',
            _category,
            widget.categories,
            (v) => setState(() => _category = v),
          ),
          const SizedBox(height: 10),
          dropdown(
            'Payment method',
            _method,
            paymentMethods,
            (v) => setState(() => _method = v),
          ),
          const SizedBox(height: 10),
          dropdown(
            'Currency',
            _currency,
            widget.currencies,
            (v) => setState(() => _currency = v),
          ),
          TextButton.icon(
            icon: const Icon(Icons.date_range_outlined),
            label: Text(
              _period == null
                  ? 'Pick date range'
                  : '${_dateLabel(_period!.start.toIso8601String())} – ${_dateLabel(_period!.end.toIso8601String())}',
            ),
            onPressed: () async {
              final range = await showDateRangePicker(
                context: context,
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
                initialDateRange: _period,
              );
              if (range != null && mounted) setState(() => _period = range);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _amount,
            onChanged: (v) => setState(() => _amount = v),
            title: const Text('Highest amount first'),
            subtitle: const Text('Grouped by currency when mixed'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop<_FilterResult>(context, (
              type: _type,
              category: _category,
              method: _method,
              currency: _currency,
              period: _period,
              byAmount: _amount,
            )),
            child: const Text('Apply filters'),
          ),
        ],
      ),
    );
  }
}

/// Structured reading of one explicit total; never invents a date or amount.
({String? merchant, String? amount, DateTime? date}) extractReceiptSuggestion(
  String text,
) {
  final lines = text
      .split(RegExp(r'[\r\n]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  String? merchant;
  for (final line in lines.take(5)) {
    if (RegExp(r'[A-Za-z]{3,}').hasMatch(line) &&
        !RegExp(
          r'^(receipt|tax invoice|invoice|cash memo|bill|welcome)\b',
          caseSensitive: false,
        ).hasMatch(line) &&
        line.length <= 75) {
      merchant = line;
      break;
    }
  }
  String? amount;
  var best = 0;
  final price = RegExp(
    r'(\d{1,3}(?:,\d{2,3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)\s*$',
  );
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (RegExp(
      r'\b(sub.?total|tax total|total tax|total items|items total|total quantity|round off|change|balance due)\b',
      caseSensitive: false,
    ).hasMatch(line))
      continue;
    final exact = RegExp(
      r'\b(grand total|amount due|total payable|amount paid|net total|net payable)\b',
      caseSensitive: false,
    ).hasMatch(line);
    final plain = RegExp(r'^total\b', caseSensitive: false).hasMatch(line);
    if (!exact && !plain) continue;
    final priority = exact ? 2 : 1;
    if (priority < best) continue;
    var found = price.firstMatch(line);
    if (found == null &&
        i + 1 < lines.length &&
        RegExp(
          r'^(?:₹|Rs\.?|INR)?\s*[\d,.]+$',
          caseSensitive: false,
        ).hasMatch(lines[i + 1])) {
      found = price.firstMatch(lines[i + 1]);
    }
    if (found != null) {
      final number = found.group(1)!.replaceAll(',', '');
      if ((double.tryParse(number) ?? 0) > 0) {
        amount = number;
        best = priority;
      }
    }
  }
  DateTime? date;
  final m = RegExp(r'\b(\d{1,2})[/.\-](\d{1,2})[/.\-](20\d{2}|\d{2})\b')
      .firstMatch(text);
  if (m != null) {
    final day = int.parse(m.group(1)!);
    final month = int.parse(m.group(2)!);
    var year = int.parse(m.group(3)!);
    if (year < 100) year += 2000;
    final candidate = DateTime(year, month, day);
    if (candidate.day == day &&
        candidate.month == month &&
        candidate.year == year)
      date = candidate;
  }
  return (merchant: merchant, amount: amount, date: date);
}

/// Deliberately conservative: a missing field stays editable, never guessed.
typedef VoiceTransactionSuggestion = ({
  String? amount,
  String? currency,
  String? type,
  String? category,
  DateTime? date,
});

VoiceTransactionSuggestion parseVoiceTransaction(String text, {DateTime? now}) {
  final source = text.trim().toLowerCase();
  final currencies = <String>{
    if (RegExp(r'₹|\b(inr|rupees?|rs)\b').hasMatch(source)) 'INR',
    if (RegExp(r'\b(usd|us dollars?|dollars?)\b|\$').hasMatch(source)) 'USD',
    if (RegExp(r'€|\b(eur|euros?)\b').hasMatch(source)) 'EUR',
    if (RegExp(r'£|\b(gbp|pounds sterling)\b').hasMatch(source)) 'GBP',
    if (RegExp(r'¥|\b(jpy|yen)\b').hasMatch(source)) 'JPY',
  };
  final explicitDates = RegExp(
    r'\b(?:[0-9]{4}[-/.][0-9]{1,2}[-/.][0-9]{1,2}|[0-9]{1,2}[-/][0-9]{1,2}(?:[-/][0-9]{2,4})?)\b',
  );
  final withoutDates = source.replaceAll(explicitDates, ' ');
  final matches = RegExp(r'\d+(?:,\d{2,3})*(?:\.\d+)?')
      .allMatches(withoutDates)
      .toList();
  final invalidMultiplier = RegExp(
    r'\b(thousand|lakh|lac|crore|million|billion|paise|cents)\b',
  ).hasMatch(source);
  String? amount;
  if (matches.length == 1 && currencies.length <= 1 && !invalidMultiplier) {
    final match = matches.single;
    final candidate = match.group(0)!.replaceAll(',', '');
    if ((match.start == 0 || !'-−'.contains(withoutDates[match.start - 1])) &&
        !RegExp(r'\b(?:minus|negative)\b').hasMatch(source)) {
      try {
        if (parseMinor(candidate, currency: currencies.firstOrNull ?? 'INR') >
            0)
          amount = candidate;
      } on FormatException {
        // Nonrepresentable amounts need manual entry.
      }
    }
  }
  final types = <String>{
    if (RegExp(r'\b(received|earned|income|salary|credited|deposit received)\b')
        .hasMatch(source))
      'income',
    if (RegExp(r'\b(spent|paid|bought|purchased|expense|cost|add)\b')
        .hasMatch(source))
      'expense',
    if (RegExp(r'\b(transfer(?:red)?|moved)\b').hasMatch(source)) 'transfer',
  };
  final type = types.length == 1 ? types.single : null;
  const keywordCategories = <String, String>{
    'food|lunch|dinner|breakfast|restaurant|cafe|café': 'Food and dining',
    'groceries|grocery|supermarket': 'Groceries',
    'petrol|diesel|fuel|cab|bus|metro|taxi': 'Transportation',
    'salary|paycheck|wages': 'Salary',
    'recharge|utility|electricity|water bill|internet bill':
        'Bills and utilities',
    'rent|landlord': 'Rent',
    'subscription|netflix|spotify': 'Subscriptions',
    'medicine|doctor|hospital|pharmacy': 'Healthcare',
    'tuition|school|college fee': 'Education',
    'gym|fitness': 'Fitness',
  };
  final categories = [
    for (final entry in keywordCategories.entries)
      if (RegExp('\\b(?:${entry.key})\\b').hasMatch(source)) entry.value,
  ];
  final day = now ?? DateTime.now();
  final relative = <int>{
    if (RegExp(r'\btoday\b').hasMatch(source)) 0,
    if (RegExp(r'\byesterday\b').hasMatch(source)) -1,
    if (RegExp(r'\btomorrow\b').hasMatch(source)) 1,
  };
  final offset = relative.length == 1 ? relative.single : null;
  return (
    amount: amount,
    currency: currencies.length == 1 ? currencies.single : null,
    type: type,
    category: categories.length == 1 && type != 'transfer'
        ? categories.single
        : null,
    date: offset == null
        ? null
        : DateTime(day.year, day.month, day.day + offset, day.hour, day.minute),
  );
}

class _TransactionEditor extends StatefulWidget {
  const _TransactionEditor({
    required this.ledger,
    this.existing,
    this.recognizeVoice,
  });
  final Future<String?> Function()? recognizeVoice;
  final Ledger ledger;
  final Map<String, dynamic>? existing;
  @override
  State<_TransactionEditor> createState() => _TransactionEditorState();
}

class _TransactionEditorState extends State<_TransactionEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(
    text: widget.existing?['title'] as String? ?? '',
  );
  late final _amount = TextEditingController(text: _initialAmount());
  late final _note = TextEditingController(
    text: widget.existing?['note'] as String? ?? '',
  );
  late final _tags = TextEditingController(
    text: (widget.existing?['tags'] as List?)?.join(', ') ?? '',
  );
  late String _type = widget.existing?['type'] as String? ?? 'expense';
  late String _category =
      widget.existing?['category'] as String? ?? spendCategories.first;
  late String _method = widget.existing?['method'] as String? ?? 'UPI';
  late String? _wallet =
      widget.existing?['walletId'] as String? ??
      _wallets.firstOrNull?['id'] as String?;
  late String? _destination = widget.existing?['toWalletId'] as String?;
  late DateTime _date =
      DateTime.tryParse(widget.existing?['date'] as String? ?? '')?.toLocal() ??
      DateTime.now();
  late bool _recurring = widget.existing?['recurring'] == true;
  late String? _receipt = widget.existing?['receiptPath'] as String?;
  bool _scanning = false;
  bool _listening = false;
  static const _voice = MethodChannel('spendsense/voice');
  bool _saving = false;
  String? _message;
  String? _newReceipt;

  List<Map<String, dynamic>> get _wallets => widget.ledger.rows('wallets');
  String get _currencyCode =>
      _wallets.where((w) => w['id'] == _wallet).firstOrNull?['currency']
          as String? ??
      widget.existing?['currency'] as String? ??
      'INR';
  bool get _isTransfer => _type == 'transfer';

  String _initialAmount() {
    final minor = widget.existing?['amountMinor'] as int?;
    if (minor == null) return '';
    final formatted = formatMoney(minor, _currency(widget.existing!));
    return formatted.replaceAll(RegExp(r'[^0-9.]'), '');
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    _tags.dispose();
    if (_newReceipt case final path?) {
      File(path).delete().ignore();
    }
    super.dispose();
  }

  Future<void> _dictate() async {
    if (_saving || _listening || _scanning) return;
    setState(() {
      _listening = true;
      _message = null;
    });
    try {
      final result =
          await (widget.recognizeVoice?.call() ??
              _voice.invokeMethod<String>('recognize'));
      if (!mounted) return;
      final transcript = String.fromCharCodes(
        (result ?? '').trim().runes.take(600),
      );
      if (transcript.isEmpty) {
        setState(
          () => _message = 'No speech was recognized. Try again or enter the transaction manually.',
        );
        return;
      }
      final draft = parseVoiceTransaction(transcript);
      final sameCurrency =
          draft.currency == null || draft.currency == _currencyCode;
      final nextTitle = String.fromCharCodes(transcript.runes.take(80));
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Review voice entry'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Heard: “$transcript”'),
                const SizedBox(height: 10),
                if (draft.type != null) Text('Type: ${_label(draft.type!)}'),
                if (draft.category != null) Text('Category: ${draft.category}'),
                if (draft.date != null)
                  Text('Date: ${_dateLabel(draft.date!.toIso8601String())}'),
                if (draft.amount != null)
                  Text(
                    'Amount: ${draft.amount} ${draft.currency ?? _currencyCode}',
                  ),
                const SizedBox(height: 10),
                Text(
                  draft.amount == null
                      ? 'No definite amount found. Enter it manually before saving.'
                      : !sameCurrency
                      ? 'Choose a ${draft.currency} wallet and enter the amount manually. No currency conversion is applied.'
                      : 'Check the details on the form. Nothing is saved yet.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Use suggestion'),
            ),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
      setState(() {
        if (_title.text.trim().isEmpty) _title.text = nextTitle;
        if (_amount.text.trim().isEmpty &&
            sameCurrency &&
            draft.amount != null) {
          _amount.text = draft.amount!;
        }
        if (widget.existing?['id'] == null) {
          if (draft.type != null) _type = draft.type!;
          if (draft.category != null) _category = draft.category!;
          if (draft.date != null) _date = draft.date!;
        }
        _message =
            'Review and save when ready. Existing title and amount were kept.';
      });
    } on MissingPluginException {
      if (mounted)
        setState(
          () => _message = 'Voice entry needs a supported Android device.',
        );
    } on PlatformException {
      if (mounted)
        setState(
          () => _message = 'Speech recognition is unavailable. Try again or enter the details manually.',
        );
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  Future<void> _scan() async {
    if (_scanning || _saving) return;
    final origin = await showModalBottomSheet<ImageSource>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take receipt photo'),
              onTap: () => Navigator.pop(sheet, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose receipt image'),
              onTap: () => Navigator.pop(sheet, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (origin == null || !mounted) return;
    setState(() {
      _scanning = true;
      _message = null;
    });
    TextRecognizer? recognizer;
    try {
      final selected = await ImagePicker().pickImage(
        source: origin,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 82,
      );
      if (selected == null || !mounted) return;
      final size = await selected.length();
      if (size <= 0 || size > _maxReceiptBytes)
        throw const FormatException('Choose an image no larger than 8 MB.');
      final bytes = await selected.readAsBytes();
      final jpg =
          bytes.length >= 3 &&
          bytes[0] == 0xff &&
          bytes[1] == 0xd8 &&
          bytes[2] == 0xff;
      final png =
          bytes.length >= 8 &&
          bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4e &&
          bytes[3] == 0x47;
      if (!jpg && !png)
        throw const FormatException('Choose a JPEG or PNG receipt.');
      final root = await getApplicationSupportDirectory();
      final folder = await Directory('${root.path}/receipts')
          .create(recursive: true);
      final path =
          '${folder.path}/receipt-${DateTime.now().microsecondsSinceEpoch}-${_receiptCounter++}.${jpg ? 'jpg' : 'png'}';
      await File(path).writeAsBytes(bytes, flush: true);
      if (!mounted) {
        await File(path).delete();
        return;
      }
      final previous = _newReceipt;
      _newReceipt = path;
      if (previous != null) File(previous).delete().ignore();
      setState(() => _receipt = path);
      recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      final raw = await recognizer.processImage(InputImage.fromFilePath(path));
      if (!mounted) return;
      final suggestion = extractReceiptSuggestion(raw.text);
      if (_title.text.isEmpty && suggestion.merchant != null)
        _title.text = suggestion.merchant!;
      if (_amount.text.isEmpty && suggestion.amount != null)
        _amount.text = suggestion.amount!;
      if (suggestion.date != null && widget.existing?['date'] == null) {
        final date = suggestion.date!;
        _date = DateTime(
          date.year,
          date.month,
          date.day,
          _date.hour,
          _date.minute,
        );
      }
      setState(
        () => _message = suggestion.amount == null
            ? 'Receipt attached. No clear total was found. Enter the amount and review before saving.'
            : 'Receipt attached. Review the suggested details and currency before saving.',
      );
    } on FormatException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (_) {
      if (mounted)
        setState(
          () => _message = _receipt == null
              ? 'Could not read this receipt. Check photo permissions or enter it manually.'
              : 'Image attached, but OCR could not read it. Enter the details manually.',
        );
    } finally {
      await recognizer?.close();
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _save() async {
    if (_saving ||
        _scanning ||
        _listening ||
        !(_form.currentState?.validate() ?? false))
      return;
    // Validate the wallet membership and currency again before writing.
    final wallet = _wallets.where((row) => row['id'] == _wallet).firstOrNull;
    final matching = _wallets
        .where(
          (row) =>
              row['id'] == _destination &&
              row['id'] != _wallet &&
              _currency(row) == _currencyCode,
        )
        .firstOrNull;
    if (wallet == null || (_isTransfer && matching == null)) {
      setState(
        () => _message = 'Choose valid wallets that use the same currency.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final row = <String, dynamic>{
        if (widget.existing?['id'] case final String id) ...{
          ...widget.existing!,
          'id': id,
        },
        'title': _title.text.trim(),
        'type': _type,
        'amountMinor': parseMinor(_amount.text, currency: _currencyCode),
        'currency': _currencyCode,
        'walletId': _wallet,
        'toWalletId': _isTransfer ? _destination : null,
        'category': _isTransfer
            ? 'Transfer'
            : (_category == 'Transfer' ? spendCategories.first : _category),
        'method': _method,
        'date': _date.toIso8601String(),
        'note': _note.text.trim(),
        'tags': _tags.text
            .split(',')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .toSet()
            .take(12)
            .toList(),
        'receiptPath': _receipt,
        'recurring': _recurring,
      };
      await widget.ledger.upsert('transactions', row);
      _newReceipt = null;
      if (widget.existing?['receiptPath'] != _receipt) {
        await _removeManagedReceipt(widget.existing?['receiptPath']);
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted)
        setState(
          () => _message =
              'Could not save. Check the amount and wallet, then retry.',
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wallets = _wallets;
    final enabled = !_saving && !_scanning && !_listening;
    final destination = wallets
        .where((w) => w['id'] != _wallet && _currency(w) == _currencyCode)
        .toList();
    final categories = <String>{
      ...spendCategories,
      if (_category != 'Transfer') _category,
      for (final r in widget.ledger.rows('categories'))
        if (r['name'] is String) r['name'] as String,
    }.toList();
    final selectedCategory = categories.contains(_category)
        ? _category
        : spendCategories.first;
    final dateText = _dateLabel(_date.toIso8601String());
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existing?['id'] == null
              ? 'New transaction'
              : 'Edit transaction',
        ),
      ),
      body: SafeArea(
        child: wallets.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Create a wallet from Wallets before adding a transaction.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                  children: [
                    Text(
                      'Transaction type',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final type in _types)
                          ChoiceChip(
                            label: Text(_label(type)),
                            selected: _type == type,
                            onSelected: enabled
                                ? (_) => setState(() {
                                    _type = type;
                                    if (!_isTransfer && _category == 'Transfer')
                                      _category = spendCategories.first;
                                  })
                                : null,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _title,
                      maxLength: 80,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Title',
                        hintText: 'e.g. Lunch at the canteen',
                      ),
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ? 'Enter a title.' : null,
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('wallet', _wallet)),
                      initialValue: wallets.any((w) => w['id'] == _wallet)
                          ? _wallet
                          : null,
                      isExpanded: true,
                      items: [
                        for (final w in wallets)
                          DropdownMenuItem(
                            value: w['id'] as String,
                            child: Text(
                              '${w['name']} · ${_currency(w)}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: enabled
                          ? (id) {
                              final previousCurrency = _currencyCode;
                              setState(() {
                                _wallet = id;
                                _destination = null;
                                if (_currencyCode != previousCurrency &&
                                    _receipt != null)
                                  _message = 'Double-check the receipt currency before saving.';
                              });
                            }
                          : null,
                      validator: (v) => v == null ? 'Select a wallet.' : null,
                      decoration: InputDecoration(
                        labelText: _isTransfer ? 'From wallet' : 'Wallet',
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_isTransfer) ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey(('destination', _destination, _wallet)),
                        initialValue:
                            destination.any((w) => w['id'] == _destination)
                            ? _destination
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'To wallet',
                        ),
                        items: [
                          for (final w in destination)
                            DropdownMenuItem(
                              value: w['id'] as String,
                              child: Text(
                                w['name']?.toString() ?? 'Wallet',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: enabled && destination.isNotEmpty
                            ? (v) => setState(() => _destination = v)
                            : null,
                        validator: (v) => v == null
                            ? 'Select a different wallet with the same currency.'
                            : null,
                      ),
                      if (destination.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'Create another wallet in this currency to make a transfer.',
                          ),
                        ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Amount ($_currencyCode)',
                        hintText: '0.00',
                      ),
                      validator: (v) {
                        try {
                          if (parseMinor(v ?? '', currency: _currencyCode) <= 0)
                            return 'Enter an amount greater than zero.';
                        } catch (_) {
                          return 'Enter a valid amount in $_currencyCode.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    if (!_isTransfer) ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey(('category', selectedCategory)),
                        decoration: const InputDecoration(
                          labelText: 'Category',
                        ),
                        initialValue: selectedCategory,
                        isExpanded: true,
                        items: [
                          for (final c in categories)
                            DropdownMenuItem(
                              value: c,
                              child: Text(c, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: enabled
                            ? (v) {
                                if (v != null) setState(() => _category = v);
                              }
                            : null,
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Create category'),
                        onPressed: enabled ? _newCategory : null,
                      ),
                    ],
                    DropdownButtonFormField<String>(
                      key: ValueKey(('method', _method)),
                      decoration: const InputDecoration(
                        labelText: 'Payment method',
                      ),
                      initialValue: paymentMethods.contains(_method)
                          ? _method
                          : 'Other',
                      isExpanded: true,
                      items: [
                        for (final m in paymentMethods)
                          DropdownMenuItem(value: m, child: Text(m)),
                      ],
                      onChanged: enabled
                          ? (v) {
                              if (v != null) setState(() => _method = v);
                            }
                          : null,
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.event_outlined),
                          label: Text(dateText),
                          onPressed: enabled
                              ? () async {
                                  final pick = await showDatePicker(
                                    context: context,
                                    initialDate: _date,
                                    firstDate: DateTime(1900),
                                    lastDate: DateTime(2200),
                                  );
                                  if (pick != null && mounted)
                                    setState(
                                      () => _date = DateTime(
                                        pick.year,
                                        pick.month,
                                        pick.day,
                                        _date.hour,
                                        _date.minute,
                                      ),
                                    );
                                }
                              : null,
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.schedule_outlined),
                          label: Text(
                            TimeOfDay.fromDateTime(_date).format(context),
                          ),
                          onPressed: enabled
                              ? () async {
                                  final time = await showTimePicker(
                                    context: context,
                                    initialTime: TimeOfDay.fromDateTime(_date),
                                  );
                                  if (time != null && mounted)
                                    setState(
                                      () => _date = DateTime(
                                        _date.year,
                                        _date.month,
                                        _date.day,
                                        time.hour,
                                        time.minute,
                                      ),
                                    );
                                }
                              : null,
                        ),
                      ],
                    ),
                    TextFormField(
                      controller: _note,
                      maxLines: 2,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                      ),
                    ),
                    TextFormField(
                      controller: _tags,
                      maxLength: 180,
                      decoration: const InputDecoration(
                        labelText: 'Tags (comma-separated, optional)',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _recurring,
                      onChanged: enabled
                          ? (v) => setState(() => _recurring = v)
                          : null,
                      title: const Text('Recurring label'),
                      subtitle: const Text(
                        'For tracking only. Set up a schedule in Recurring.',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: enabled ? _dictate : null,
                      icon: const Icon(Icons.mic_none_rounded),
                      label: Text(_listening ? 'Listening…' : 'Enter by voice'),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 7),
                      child: Text(
                        'Uses your device’s speech service, which may need internet. Review before saving.',
                      ),
                    ),
                    if (_type == 'expense')
                      OutlinedButton.icon(
                        onPressed: enabled ? _scan : null,
                        icon: Icon(
                          _receipt == null
                              ? Icons.document_scanner_outlined
                              : Icons.image_outlined,
                        ),
                        label: Text(
                          _scanning
                              ? 'Reading receipt…'
                              : _receipt == null
                              ? 'Scan or attach a receipt'
                              : 'Replace receipt',
                        ),
                      ),
                    if (_receipt case final path?) ...[
                      const SizedBox(height: 8),
                      Image.file(
                        File(path),
                        height: 110,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) =>
                            const Text('Receipt not stored on this device.'),
                      ),
                      TextButton(
                        onPressed: enabled
                            ? () {
                                final temp = _newReceipt;
                                if (temp != null) File(temp).delete().ignore();
                                _newReceipt = null;
                                setState(() => _receipt = null);
                              }
                            : null,
                        child: const Text('Remove receipt'),
                      ),
                    ],
                    if (_message != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(_message!),
                      ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: enabled ? _save : null,
                      child: Text(_saving ? 'Saving…' : 'Save transaction'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Future<void> _newCategory() async {
    final controller = TextEditingController();
    try {
      final value = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Create category'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 36,
            decoration: const InputDecoration(labelText: 'Category name'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (value == null || value.isEmpty || !mounted) return;
      final existingNames = [
        ...spendCategories,
        for (final r in widget.ledger.rows('categories'))
          r['name']?.toString() ?? '',
      ];
      final existing = existingNames
          .where((n) => n.toLowerCase() == value.toLowerCase())
          .firstOrNull;
      if (existing == null)
        await widget.ledger.upsert('categories', {'name': value});
      if (mounted) setState(() => _category = existing ?? value);
    } catch (_) {
      if (mounted)
        setState(() => _message = 'Could not save the category. Try again.');
    } finally {
      // Let the dialog complete its reverse animation before disposing its controller.
      Future<void>.delayed(
        const Duration(milliseconds: 350),
        controller.dispose,
      );
    }
  }
}
