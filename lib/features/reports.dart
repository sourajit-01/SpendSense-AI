import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/ledger.dart';
import 'analytics.dart';

const csvHeaders = [
  'Date',
  'Title',
  'Type',
  'Currency',
  'Amount (minor units)',
  'Category',
  'Payment method',
  'Wallet',
  'Destination wallet',
];

String _csvField(Object? value, {bool spreadsheetSafe = true}) {
  var s = value?.toString() ?? '';
  // Quotes alone do not stop CSV formula evaluation in spreadsheets.
  if (spreadsheetSafe && RegExp(r'^[\s\uFEFF]*[=+@-]').hasMatch(s)) {
    s = "'$s";
  }
  return '"${s.replaceAll('"', '""')}"';
}

String spendCsv(
  List<Map<String, dynamic>> rows,
  Map<String, String> walletNames,
) {
  final lines = <String>[csvHeaders.map(_csvField).join(',')];
  for (final row in rows) {
    final cells = [
      row['date'],
      row['title'],
      row['type'],
      row['currency'],
      spendAmount(row),
      row['category'],
      row['method'],
      walletNames[row['walletId']] ?? row['walletId'],
      walletNames[row['toWalletId']] ?? row['toWalletId'],
    ];
    lines.add(cells.map(_csvField).join(','));
  }
  return '${lines.join('\r\n')}\r\n';
}

/// RFC 4180-style comma CSV, including quoted newlines and doubled quotes.
/// Reject unclosed/broken quotes rather than guessing at money fields.
List<List<String>> parseSpendCsv(String contents) {
  final value = contents.startsWith('\uFEFF')
      ? contents.substring(1)
      : contents;
  final rows = <List<String>>[];
  var row = <String>[];
  var field = StringBuffer();
  var inQuotes = false;
  var closedQuote = false;

  void pushField() {
    row.add(field.toString());
    field = StringBuffer();
    closedQuote = false;
  }

  void pushRow() {
    pushField();
    if (row.any((value) => value.trim().isNotEmpty)) rows.add(row);
    row = <String>[];
    if (rows.length > 1001) {
      throw const FormatException(
        'This importer accepts up to 1,000 transactions per file.',
      );
    }
  }

  for (var i = 0; i < value.length; i++) {
    final c = value[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < value.length && value[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
          closedQuote = true;
        }
      } else {
        field.write(c);
      }
    } else if (c == ',') {
      pushField();
    } else if (c == '\r' || c == '\n') {
      if (c == '\r' && i + 1 < value.length && value[i + 1] == '\n') i++;
      pushRow();
    } else if (c == '"' && !closedQuote && field.isEmpty) {
      inQuotes = true;
    } else if (closedQuote || c == '"') {
      throw const FormatException(
        'Invalid CSV quoting. Check the source file.',
      );
    } else {
      field.write(c);
    }
    if (field.length > 40000 || row.length > 100) {
      throw const FormatException(
        'The CSV contains an oversized field or row.',
      );
    }
  }
  if (inQuotes)
    throw const FormatException('A CSV field has an unclosed quote.');
  if (row.isNotEmpty || field.isNotEmpty || closedQuote) pushRow();
  return rows;
}

String _pdfSafe(Object? value) {
  final src = value?.toString() ?? '';
  final ascii = src
      .replaceAll(RegExp(r'[\r\n\t]'), ' ')
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
  return ascii
      .replaceAll(r'\', r'\\')
      .replaceAll('(', r'\(')
      .replaceAll(')', r'\)');
}

String _pdfAmount(int minor, String currency) => formatMoney(minor, currency)
    .replaceAll('−', '-')
    .replaceFirst(RegExp(r'[\u00A0\u202F]'), ' ')
    .replaceAll(RegExp(r'[^0-9.,+\-()]'), '');

String _shortDate(Object? value) {
  final d = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  return d == null ? 'Unknown' : d.toIso8601String().substring(0, 10);
}

String _short(String s, int limit) =>
    s.characters.length <= limit ? s : '${s.characters.take(limit - 3)}...';

/// Compact safe PDF 1.4 writer with ASCII text. No external font, network,
/// active PDF content, or third-party document processor is required.
List<int> spendPdf(
  List<Map<String, dynamic>> rows,
  String currency,
  String period,
) {
  final summary = SpendSummary(rows);
  final pages = <StringBuffer>[];
  late StringBuffer current;
  var y = 0;
  void line(String text, {int x = 41, int size = 10, int? baseline}) {
    current.writeln(
      '0.07 0.16 0.2 rg BT /F1 $size Tf 1 0 0 1 $x '
      '${baseline ?? y} Tm (${_pdfSafe(text)}) Tj ET',
    );
    if (baseline == null) y -= size + 7;
  }

  void page() {
    current = StringBuffer();
    pages.add(current);
    y = 802;
    line('SpendSense AI', size: 24);
    line('Financial report | $currency | $period', size: 11);
    y -= 8;
  }

  void tableHeader() {
    current.writeln('0.91 0.95 0.95 rg 38 ${y - 6} 515 20 re f');
    line('Date', baseline: y);
    line('Transaction', x: 112, baseline: y);
    line('Type', x: 350, baseline: y);
    line('Amount ($currency)', x: 448, baseline: y);
    y -= 24;
  }

  page();
  line('Income: $currency ${_pdfAmount(summary.income, currency)}');
  line('Expenses: $currency ${_pdfAmount(summary.expenses, currency)}');
  line('Net cash flow: $currency ${_pdfAmount(summary.net, currency)}');
  line('Totals exclude transfers; the table includes them.');
  y -= 8;
  line('Top expense categories', size: 13);
  if (summary.categories.isEmpty) line('No expenses in this report.');
  for (final e in SpendSummary.ordered(summary.categories).take(8)) {
    line(_short(e.key, 26), baseline: y);
    if (summary.expenses > 0) {
      current.writeln(
        '0.06 0.46 0.37 rg 204 ${y - 1} '
        '${(200 * e.value / summary.expenses).round()} 8 re f',
      );
    }
    line('$currency ${_pdfAmount(e.value, currency)}', x: 430, baseline: y);
    y -= 16;
  }
  y -= 13;
  tableHeader();
  for (final row in rows) {
    if (y < 64) {
      page();
      tableHeader();
    }
    line(_shortDate(row['date']), baseline: y);
    final title = _short(row['title']?.toString() ?? 'Untitled', 42);
    line(title, x: 112, baseline: y);
    line(row['type']?.toString() ?? 'Other', x: 350, baseline: y);
    line(_pdfAmount(spendAmount(row), currency), x: 448, baseline: y);
    y -= 15;
  }
  if (rows.isEmpty) line('No transactions for this report.');

  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Count ${pages.length} /Kids '
        '[${List.generate(pages.length, (i) => '${4 + i * 2} 0 R').join(' ')}] >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  for (var i = 0; i < pages.length; i++) {
    final stream =
        '${pages[i]}0.31 0.39 0.42 rg BT /F1 9 Tf '
        '1 0 0 1 41 31 Tm (Page ${i + 1} of ${pages.length}) Tj ET\n';
    objects.add(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
      '/Resources << /Font << /F1 3 0 R >> >> /Contents ${5 + i * 2} 0 R >>',
    );
    objects.add(
      '<< /Length ${ascii.encode(stream).length} >>\nstream\n${stream}endstream',
    );
  }

  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  var offset = pdf.length;
  for (var i = 0; i < objects.length; i++) {
    final object = '${i + 1} 0 obj\n${objects[i]}\nendobj\n';
    offsets.add(offset);
    pdf.write(object);
    offset += object.length;
  }
  pdf.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final position in offsets) {
    pdf.write('${position.toString().padLeft(10, '0')} 00000 n \n');
  }
  pdf.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
    'startxref\n$offset\n%%EOF\n',
  );
  return ascii.encode(pdf.toString());
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.ledger});
  final Ledger ledger;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  final now = DateTime.now();
  String currency = 'INR';
  String selection = 'month';
  String category = '';
  String wallet = '';
  DateTimeRange? custom;
  bool busy = false;

  LedgerPeriod? get period => switch (selection) {
    'all' => null,
    'day' => LedgerPeriod(
      DateTime(now.year, now.month, now.day),
      DateTime(now.year, now.month, now.day + 1),
    ),
    'week' => LedgerPeriod(
      DateTime(now.year, now.month, now.day - now.weekday + 1),
      DateTime(now.year, now.month, now.day - now.weekday + 8),
    ),
    'year' => LedgerPeriod(DateTime(now.year), DateTime(now.year + 1)),
    'custom' when custom != null => LedgerPeriod(
      custom!.start,
      DateTime(custom!.end.year, custom!.end.month, custom!.end.day + 1),
    ),
    _ => LedgerPeriod.month(now),
  };

  String get periodLabel {
    final p = period;
    if (p == null) return 'All dates';
    final last = DateTime(p.end.year, p.end.month, p.end.day - 1);
    return '${_shortDate(p.start.toIso8601String())} to '
        '${_shortDate(last.toIso8601String())}';
  }

  Future<void> selectPeriod(String? value) async {
    if (value == null) return;
    if (value == 'custom') {
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(now.year + 10),
        initialDateRange: custom,
      );
      if (!mounted || range == null) return;
      setState(() {
        custom = range;
        selection = value;
      });
    } else {
      setState(() => selection = value);
    }
  }

  Future<void> export(
    bool pdf,
    List<Map<String, dynamic>> rows,
    Map<String, String> wallets,
  ) async {
    final fileType = pdf ? 'PDF' : 'CSV';
    final targetCurrency = currency;
    final label = periodLabel;
    final approval = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Create $fileType report?'),
        content: Text(
          'The file will contain ${rows.length} $targetCurrency transactions '
          'and may include private descriptions. Only share it with someone '
          'you trust.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (!mounted || approval != true) return;
    setState(() => busy = true);
    try {
      final root = await getTemporaryDirectory();
      final file = File(
        '${root.path}/SpendSense-$targetCurrency-'
        '${DateTime.now().millisecondsSinceEpoch}.${pdf ? 'pdf' : 'csv'}',
      );
      if (pdf) {
        await file.writeAsBytes(
          spendPdf(rows, targetCurrency, label),
          flush: true,
        );
      } else {
        await file.writeAsString(
          '\uFEFF${spendCsv(rows, wallets)}',
          flush: true,
        );
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(file.path, mimeType: pdf ? 'application/pdf' : 'text/csv'),
          ],
          subject: 'SpendSense $fileType report',
        ),
      );
    } catch (_) {
      if (mounted) _notice('Could not prepare or share the report.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> import() async {
    setState(() => busy = true);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );
      if (result.isEmpty || !mounted) return;
      final file = result.single;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        if (bytes.length + chunk.length > 2 * 1024 * 1024) {
          throw const FormatException(
            'Choose a UTF-8 CSV file smaller than 2 MB.',
          );
        }
        bytes.add(chunk);
      }
      if (!mounted) return;
      final rows = parseSpendCsv(utf8.decode(bytes.takeBytes()));
      if (rows.length < 2) {
        _notice('The CSV needs a header row and at least one transaction.');
        return;
      }
      final count = await Navigator.of(context).push<int>(
        MaterialPageRoute(
          builder: (_) => _ImportPreview(ledger: widget.ledger, rows: rows),
        ),
      );
      if (mounted && count != null) _notice('Imported $count transactions.');
    } on FormatException catch (e) {
      if (mounted) _notice(e.message);
    } catch (_) {
      if (mounted) _notice('Could not read that CSV file.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.ledger,
    builder: (context, _) {
      final walletNames = {
        for (final row in widget.ledger.rows('wallets'))
          row['id'].toString(): row['name'].toString(),
      };
      final effectiveWallet = walletNames.containsKey(wallet) ? wallet : '';
      final all = reportTransactions(widget.ledger, currency, period);
      final categories = {
        for (final row in all)
          if (row['category'] is String &&
              row['category'].toString().isNotEmpty)
            row['category'].toString(),
        if (category.isNotEmpty) category,
      }.toList()..sort();
      final rows = all
          .where(
            (row) =>
                (category.isEmpty || row['category'] == category) &&
                (effectiveWallet.isEmpty ||
                    row['walletId'] == effectiveWallet ||
                    row['toWalletId'] == effectiveWallet),
          )
          .toList();
      return Scaffold(
        appBar: AppBar(title: const Text('Reports & import')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
          children: [
            Text(
              'Export your records',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 10),
            const Text(
              'Reports use your recorded transactions in one currency.',
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              key: ValueKey(selection),
              initialValue: selection,
              decoration: const InputDecoration(labelText: 'Period'),
              items: const [
                DropdownMenuItem(value: 'day', child: Text('Today')),
                DropdownMenuItem(value: 'week', child: Text('This week')),
                DropdownMenuItem(value: 'month', child: Text('This month')),
                DropdownMenuItem(value: 'year', child: Text('This year')),
                DropdownMenuItem(value: 'all', child: Text('All dates')),
                DropdownMenuItem(value: 'custom', child: Text('Custom range')),
              ],
              onChanged: busy ? null : selectPeriod,
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey(currency),
              initialValue: currency,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: [
                for (final value in {
                  ...reportCurrencies(widget.ledger),
                  currency,
                })
                  DropdownMenuItem(value: value, child: Text(value)),
              ],
              onChanged: busy
                  ? null
                  : (value) {
                      if (value != null)
                        setState(() {
                          currency = value;
                          category = '';
                        });
                    },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey('category-$category'),
              initialValue: category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('All categories'),
                ),
                for (final value in categories)
                  DropdownMenuItem(
                    value: value,
                    child: Text(value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (value) => setState(() => category = value ?? ''),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey(('wallet', effectiveWallet)),
              initialValue: effectiveWallet,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Wallet'),
              items: [
                const DropdownMenuItem(value: '', child: Text('All wallets')),
                for (final e in walletNames.entries)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text(e.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (value) => setState(() => wallet = value ?? ''),
            ),
            const SizedBox(height: 15),
            Text('$periodLabel · ${rows.length} transactions'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : () => export(true, rows, walletNames),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Share PDF report'),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : () => export(false, rows, walletNames),
              icon: const Icon(Icons.table_view_outlined),
              label: const Text('Share CSV'),
            ),
            const SizedBox(height: 22),
            const Divider(),
            Text(
              'Import transactions',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 10),
            const Text(
              'Map CSV columns, review duplicates and errors, then confirm. No entries are saved during preview.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy || walletNames.isEmpty ? null : import,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Choose CSV file'),
            ),
            if (walletNames.isEmpty)
              const Text('Create a wallet before importing.'),
            if (widget.ledger.rows('import_history').isNotEmpty) ...[
              const SizedBox(height: 12),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                leading: const Icon(Icons.history_outlined),
                title: const Text('Recent imports'),
                children: [
                  for (final row
                      in widget.ledger.rows('import_history').take(8))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${row['count']} transactions imported'),
                      trailing: Text(_shortDate(row['date'])),
                    ),
                ],
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _ImportPreview extends StatefulWidget {
  const _ImportPreview({required this.ledger, required this.rows});
  final Ledger ledger;
  final List<List<String>> rows;
  @override
  State<_ImportPreview> createState() => _ImportPreviewState();
}

class _ImportPreviewState extends State<_ImportPreview> {
  late final headers = widget.rows.first;
  late int date = _find(['date', 'transaction date', 'posted date']);
  late int title = _find(['title', 'merchant', 'description', 'narration']);
  late int amount = _find(['amount (minor units)', 'amount', 'value']);
  late int type = _find(['type', 'transaction type']);
  late int currencyColumn = _find(['currency', 'currency code']);
  late int category = _find(['category']);
  late bool rawMinor =
      amount >= 0 && headers[amount].toLowerCase().contains('minor units');
  late String wallet = widget.ledger.rows('wallets').first['id'].toString();
  String defaultType = 'expense';
  bool saving = false;
  String? saveError;

  int _find(List<String> synonyms) => headers.indexWhere(
    (header) => synonyms.contains(header.trim().toLowerCase()),
  );

  String _at(List<String> row, int index) =>
      index >= 0 && row.length > index ? row[index].trim() : '';

  String _identity(Map<String, dynamic> row) => jsonEncode([
    row['walletId'],
    row['title']?.toString().trim().toLowerCase(),
    row['amountMinor'],
    row['type'],
    row['currency'],
    _shortDate(row['date']),
  ]);

  ({List<Map<String, dynamic>> pending, List<String> errors, int duplicates})
  scan() {
    final errors = <String>[];
    final pending = <Map<String, dynamic>>[];
    var duplicates = 0;
    if (date < 0 || title < 0 || amount < 0)
      return (
        pending: pending,
        errors: ['Map the date, title, and amount columns to continue.'],
        duplicates: duplicates,
      );
    final matches = widget.ledger
        .rows('wallets')
        .where((r) => r['id'] == wallet);
    if (matches.isEmpty)
      return (
        pending: pending,
        errors: ['Select a destination wallet.'],
        duplicates: duplicates,
      );
    final w = matches.first;
    final currency = w['currency']?.toString() ?? 'INR';
    final known = widget.ledger.rows('transactions').map(_identity).toSet();
    for (var i = 1; i < widget.rows.length; i++) {
      final row = widget.rows[i];
      final sourceDate = _at(row, date);
      final parsedDate = DateTime.tryParse(sourceDate)?.toLocal();
      final name = _at(row, title);
      final sourceCurrency = _at(row, currencyColumn).toUpperCase();
      final kind = type < 0 ? defaultType : _at(row, type).toLowerCase();
      if (parsedDate == null ||
          !RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(sourceDate) ||
          DateTime.tryParse(sourceDate.substring(0, 10))
                  ?.toIso8601String()
                  .substring(0, 10) !=
              sourceDate.substring(0, 10) ||
          name.isEmpty ||
          name.characters.length > 100 ||
          !{'income', 'expense'}.contains(kind) ||
          (sourceCurrency.isNotEmpty && sourceCurrency != currency)) {
        errors.add(
          'Row ${i + 1}: check date (YYYY-MM-DD), title, type, and wallet currency.',
        );
        continue;
      }
      int result;
      try {
        final value = _at(row, amount);
        result = rawMinor
            ? (int.tryParse(value) ?? 0)
            : parseMinor(value, currency: currency);
      } catch (_) {
        result = 0;
      }
      if (result <= 0 || result > 999999999999) {
        errors.add('Row ${i + 1}: amount must be positive and valid.');
        continue;
      }
      final mapped = <String, dynamic>{
        'date': parsedDate.toIso8601String(),
        'title': name,
        'amountMinor': result,
        'type': kind,
        'currency': currency,
        'walletId': wallet,
        'category': _at(row, category).isEmpty
            ? 'Other'
            : _short(_at(row, category), 60),
        'method': 'Other',
        'tags': <String>[],
        'recurring': false,
      };
      if (!known.add(_identity(mapped))) {
        duplicates++;
        continue;
      }
      pending.add(mapped);
    }
    return (pending: pending, errors: errors, duplicates: duplicates);
  }

  Future<void> save(List<Map<String, dynamic>> rows) async {
    setState(() {
      saving = true;
      saveError = null;
    });
    var count = 0;
    try {
      for (final row in rows) {
        await widget.ledger.upsert('transactions', row);
        count++;
      }
      await widget.ledger.upsert('import_history', {
        'date': DateTime.now().toIso8601String(),
        'count': count,
      });
      if (mounted) Navigator.pop(context, count);
    } catch (_) {
      if (mounted)
        setState(() {
          saving = false;
          saveError =
              'Saved $count rows before an error. Reopen the preview to '
              'skip rows already saved.';
        });
    }
  }

  Widget mapping(String label, int index, ValueChanged<int> onChange) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: DropdownButtonFormField<int>(
          initialValue: index,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            const DropdownMenuItem(value: -1, child: Text('Not mapped')),
            for (var i = 0; i < headers.length; i++)
              DropdownMenuItem(
                value: i,
                child: Text(
                  '${i + 1}. ${headers[i]}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: saving
              ? null
              : (value) {
                  if (value != null) setState(() => onChange(value));
                },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final result = scan();
    return Scaffold(
      appBar: AppBar(title: const Text('Review CSV import')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        children: [
          const Text(
            'Choose a destination wallet. This importer accepts income and '
            'expenses, not wallet transfers. Dates use YYYY-MM-DD or ISO format.',
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue:
                widget.ledger.rows('wallets').any((row) => row['id'] == wallet)
                ? wallet
                : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Destination wallet'),
            items: [
              for (final row in widget.ledger.rows('wallets'))
                DropdownMenuItem(
                  value: row['id'].toString(),
                  child: Text(
                    '${row['name']} · ${row['currency']}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: saving
                ? null
                : (value) {
                    if (value != null) setState(() => wallet = value);
                  },
          ),
          const SizedBox(height: 12),
          mapping('Date column', date, (v) => date = v),
          mapping('Title column', title, (v) => title = v),
          mapping('Amount column', amount, (v) {
            amount = v;
            rawMinor =
                v >= 0 && headers[v].toLowerCase().contains('minor units');
          }),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Amounts are already in minor units'),
            subtitle: const Text('For example, 25000 paise is ₹250.00.'),
            value: rawMinor,
            onChanged: saving
                ? null
                : (value) => setState(() => rawMinor = value),
          ),
          mapping('Type column (optional)', type, (v) => type = v),
          if (type < 0) ...[
            DropdownButtonFormField<String>(
              initialValue: defaultType,
              decoration: const InputDecoration(
                labelText: 'Default transaction type',
              ),
              items: const [
                DropdownMenuItem(value: 'expense', child: Text('Expense')),
                DropdownMenuItem(value: 'income', child: Text('Income')),
              ],
              onChanged: saving
                  ? null
                  : (value) {
                      if (value != null) setState(() => defaultType = value);
                    },
            ),
            const SizedBox(height: 9),
          ],
          mapping(
            'Currency column (optional)',
            currencyColumn,
            (v) => currencyColumn = v,
          ),
          mapping('Category column (optional)', category, (v) => category = v),
          const SizedBox(height: 10),
          Text(
            '${result.pending.length} ready · ${result.duplicates} duplicates · '
            '${result.errors.length} issues',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final issue in result.errors.take(5))
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(issue)),
          if (result.errors.length > 5)
            Text('Plus ${result.errors.length - 5} more issues.'),
          for (final row in result.pending.take(5))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(row['title'].toString()),
              subtitle: Text(_shortDate(row['date'])),
              trailing: Text(
                formatMoney(spendAmount(row), row['currency'] as String),
              ),
            ),
          if (result.pending.length > 5)
            Text('Plus ${result.pending.length - 5} more valid transactions.'),
          if (saveError != null) Text(saveError!),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: saving || result.pending.isEmpty
                ? null
                : () => save(result.pending),
            child: Text(
              saving
                  ? 'Saving…'
                  : 'Import ${result.pending.length} valid transactions',
            ),
          ),
        ],
      ),
    );
  }
}
