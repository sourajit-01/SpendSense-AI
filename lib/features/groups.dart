import 'package:material_ui/material_ui.dart';

import '../core/ledger.dart';
import '../core/splits.dart';

const _groups = 'localGroups';
const _expenses = 'localGroupExpenses';
const _settlements = 'localGroupSettlements';

class GroupsPage extends StatelessWidget {
  const GroupsPage({super.key, required this.ledger, required this.cloudReady});
  final Ledger ledger;
  final bool cloudReady;

  Future<void> _create(BuildContext context) async {
    final result = await showDialog<LedgerRow>(
      context: context,
      builder: (_) => const _GroupEditor(),
    );
    if (result != null) await ledger.upsert(_groups, result);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Shared expenses')),
    body: ListenableBuilder(
      listenable: ledger,
      builder: (context, _) {
        final groups = ledger.rows(_groups);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            const ListTile(
              leading: Icon(Icons.phone_android_outlined),
              title: Text('On this device'),
              subtitle: Text(
                'Track and settle splits here. Groups are not shared with other accounts, and no payments are sent.',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () => _create(context),
              icon: const Icon(Icons.add),
              label: const Text('Create expense group'),
            ),
            const SizedBox(height: 12),
            if (groups.isEmpty)
              const ListTile(
                leading: Icon(Icons.groups_outlined),
                title: Text('No expense groups yet'),
                subtitle: Text(
                  'Start with roommates, a trip, or a shared dinner.',
                ),
              ),
            for (final group in groups)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: Text(group['name'] as String),
                  subtitle: Text(
                    '${(group['members'] as List).length} people · ${group['currency']}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _GroupDetail(
                        ledger: ledger,
                        id: group['id'] as String,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _GroupEditor extends StatefulWidget {
  const _GroupEditor({this.existing});
  final LedgerRow? existing;
  @override
  State<_GroupEditor> createState() => _GroupEditorState();
}

class _GroupEditorState extends State<_GroupEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(
    text: widget.existing?['name'] as String?,
  );
  final names = TextEditingController();
  var currency = 'INR';

  @override
  void dispose() {
    name.dispose();
    names.dispose();
    super.dispose();
  }

  List<String> get members => names.text
      .split(RegExp(r'[,\n]'))
      .map((v) => v.trim())
      .where((v) => v.isNotEmpty)
      .toList();

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return AlertDialog(
      title: Text(existing == null ? 'Create expense group' : 'Rename group'),
      content: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Group name'),
                validator: (v) => v!.trim().isEmpty ? 'Enter a name.' : null,
              ),
              if (existing == null) ...[
                TextFormField(
                  controller: names,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'People',
                    helperText: 'Separate names with commas or new lines.',
                  ),
                  validator: (_) {
                    final people = members;
                    if (people.length < 2 ||
                        people.length > 25 ||
                        people.any((v) => v.length > 48)) {
                      return 'Enter 2–25 names, up to 48 characters each.';
                    }
                    if (people.map((v) => v.toLowerCase()).toSet().length !=
                        people.length) {
                      return 'Use a different name for each person.';
                    }
                    return null;
                  },
                ),
                DropdownButtonFormField<String>(
                  initialValue: currency,
                  decoration: const InputDecoration(labelText: 'Currency'),
                  items: [
                    for (final code in const [
                      'INR',
                      'USD',
                      'EUR',
                      'GBP',
                      'JPY',
                    ])
                      DropdownMenuItem(value: code, child: Text(code)),
                  ],
                  onChanged: (v) => setState(() => currency = v ?? currency),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) return;
            Navigator.pop<LedgerRow>(
              context,
              existing == null
                  ? {
                      'name': name.text.trim(),
                      'members': members,
                      'currency': currency,
                    }
                  : {...existing, 'name': name.text.trim()},
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _GroupDetail extends StatelessWidget {
  const _GroupDetail({required this.ledger, required this.id});
  final Ledger ledger;
  final String id;

  List<LedgerRow> _related(String key) =>
      ledger.rows(key).where((row) => row['groupId'] == id).toList();

  Map<String, int> _balances(
    List<String> members,
    List<LedgerRow> expenses,
    List<LedgerRow> settlements,
  ) {
    final balances = {for (final member in members) member: 0};
    for (final expense in expenses) {
      final payer = expense['payer'] as String;
      balances.update(payer, (n) => n + (expense['amountMinor'] as int));
      for (final item in (expense['shares'] as Map).entries) {
        balances.update(item.key as String, (n) => n - (item.value as int));
      }
    }
    for (final entry in settlements) {
      final amount = entry['amountMinor'] as int;
      balances.update(entry['from'] as String, (n) => n + amount);
      balances.update(entry['to'] as String, (n) => n - amount);
    }
    return balances;
  }

  Future<void> _editExpense(
    BuildContext context,
    LedgerRow group, [
    LedgerRow? existing,
  ]) async {
    final result = await showDialog<LedgerRow>(
      context: context,
      builder: (_) => _ExpenseEditor(group: group, existing: existing),
    );
    if (result != null) {
      await ledger.upsert(_expenses, {...result, 'groupId': id});
    }
  }

  Future<bool> _confirm(
    BuildContext context,
    String title,
    String detail,
    String action,
  ) async =>
      (await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      )) ??
      false;

  Future<void> _deleteGroup(BuildContext context) async {
    if (!await _confirm(
      context,
      'Delete this group?',
      'This removes its expenses and settlement history from this device.',
      'Delete group',
    )) {
      return;
    }
    for (final expense in _related(_expenses)) {
      await ledger.remove(_expenses, expense['id'] as String);
    }
    for (final payment in _related(_settlements)) {
      await ledger.remove(_settlements, payment['id'] as String);
    }
    await ledger.remove(_groups, id);
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ledger,
    builder: (context, _) {
      final group = ledger.row(_groups, id);
      if (group == null) return const Scaffold(body: SizedBox());
      final currency = group['currency'] as String;
      final members = (group['members'] as List).cast<String>();
      final expenses = _related(_expenses);
      final history = _related(_settlements);
      final balances = _balances(members, expenses, history);
      final suggestions = suggestSettlements(balances);
      final spent = expenses.fold<int>(
        0,
        (sum, entry) => sum + (entry['amountMinor'] as int),
      );
      final header = Theme.of(context).textTheme.titleLarge;
      return Scaffold(
        appBar: AppBar(
          title: Text(group['name'] as String),
          actions: [
            PopupMenuButton<String>(
              onSelected: (action) async {
                if (action == 'delete') {
                  await _deleteGroup(context);
                } else {
                  final updated = await showDialog<LedgerRow>(
                    context: context,
                    builder: (_) => _GroupEditor(existing: group),
                  );
                  if (updated != null) await ledger.upsert(_groups, updated);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'rename', child: Text('Rename group')),
                PopupMenuItem(value: 'delete', child: Text('Delete group')),
              ],
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              title: Text(formatMoney(spent, currency), style: header),
              subtitle: const Text(
                'Total shared expenses · saved on this device',
              ),
            ),
            FilledButton.icon(
              onPressed: () => _editExpense(context, group),
              icon: const Icon(Icons.add),
              label: const Text('Add shared expense'),
            ),
            const SizedBox(height: 20),
            Text('Balances', style: header),
            for (final member in members)
              ListTile(
                dense: true,
                title: Text(member),
                trailing: Text(
                  balances[member] == 0
                      ? 'Settled'
                      : '${balances[member]! > 0 ? 'Gets back' : 'Owes'} ${formatMoney(balances[member]!.abs(), currency)}',
                ),
              ),
            const SizedBox(height: 12),
            Text('Suggested settlements', style: header),
            if (suggestions.isEmpty)
              const ListTile(title: Text('No outstanding balances.')),
            for (final transfer in suggestions)
              Card(
                child: ListTile(
                  title: Text('${transfer.from} → ${transfer.to}'),
                  subtitle: Text(formatMoney(transfer.amount, currency)),
                  trailing: TextButton(
                    onPressed: () async {
                      final accepted = await _confirm(
                        context,
                        'Record this settlement?',
                        'Only record it after the payment happened elsewhere. SpendSense will not send money.',
                        'Record',
                      );
                      if (!accepted) return;
                      final current = suggestSettlements(
                        _balances(
                          members,
                          _related(_expenses),
                          _related(_settlements),
                        ),
                      );
                      if (!current.contains(transfer)) return;
                      await ledger.upsert(_settlements, {
                        'groupId': id,
                        'from': transfer.from,
                        'to': transfer.to,
                        'amountMinor': transfer.amount,
                        'date': DateTime.now().toIso8601String(),
                      });
                    },
                    child: const Text('Mark settled'),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Text('Expenses', style: header),
            if (expenses.isEmpty)
              const ListTile(title: Text('No shared expenses yet.')),
            for (final expense in expenses)
              Card(
                child: ListTile(
                  title: Text(expense['title'] as String),
                  subtitle: Text(
                    '${expense['payer']} paid ${formatMoney(expense['amountMinor'] as int, currency)} · ${expense['mode']} split',
                  ),
                  onTap: () => _editExpense(context, group, expense),
                  trailing: IconButton(
                    tooltip: 'Delete expense',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await _confirm(
                        context,
                        'Delete shared expense?',
                        'Group balances will be recalculated.',
                        'Delete',
                      )) {
                        await ledger.remove(_expenses, expense['id'] as String);
                      }
                    },
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Text('Settlement history', style: header),
            if (history.isEmpty)
              const ListTile(title: Text('No recorded settlements.')),
            for (final entry in history)
              ListTile(
                title: Text('${entry['from']} → ${entry['to']}'),
                subtitle: Text(
                  '${formatMoney(entry['amountMinor'] as int, currency)} · ${(entry['date'] as String).split('T').first}',
                ),
                trailing: IconButton(
                  tooltip: 'Undo settlement',
                  icon: const Icon(Icons.undo),
                  onPressed: () async {
                    if (await _confirm(
                      context,
                      'Undo settlement?',
                      'Group balances will be recalculated.',
                      'Undo',
                    )) {
                      await ledger.remove(_settlements, entry['id'] as String);
                    }
                  },
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _ExpenseEditor extends StatefulWidget {
  const _ExpenseEditor({required this.group, this.existing});
  final LedgerRow group;
  final LedgerRow? existing;
  @override
  State<_ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends State<_ExpenseEditor> {
  final form = GlobalKey<FormState>();
  late final members = (widget.group['members'] as List).cast<String>();
  late final currency = widget.group['currency'] as String;
  late final title = TextEditingController(
    text: widget.existing?['title'] as String?,
  );
  late final amount = TextEditingController(
    text: _decimal(widget.existing?['amountMinor'] as int?, currency),
  );
  late var payer = widget.existing?['payer'] as String? ?? members.first;
  late var mode = SplitMode.values.firstWhere(
    (mode) => mode.name == widget.existing?['mode'],
    orElse: () => SplitMode.equal,
  );
  late final selected = widget.existing == null
      ? members.toSet()
      : (widget.existing!['shares'] as Map).keys.cast<String>().toSet();
  late final weights = <String, TextEditingController>{
    for (final member in members)
      member: TextEditingController(
        text: _decimal(
          (widget.existing?['weights'] as Map?)?[member] as int?,
          mode == SplitMode.percentage ? 'INR' : currency,
        ),
      ),
  };
  String? error;

  static String _decimal(int? value, String currency) {
    if (value == null) return '';
    final n = currencyDecimals(currency);
    final digits = value.toString().padLeft(n + 1, '0');
    if (n == 0) return digits;
    return '${digits.substring(0, digits.length - n)}.${digits.substring(digits.length - n)}';
  }

  @override
  void dispose() {
    title.dispose();
    amount.dispose();
    for (final controller in weights.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!form.currentState!.validate()) return;
    try {
      final total = parseMinor(amount.text, currency: currency);
      final inputs = mode == SplitMode.equal
          ? <String, int>{}
          : {
              for (final person in selected)
                person: parseMinor(
                  weights[person]!.text,
                  currency: mode == SplitMode.percentage ? 'INR' : currency,
                ),
            };
      final shares = splitMinor(
        total,
        selected.toList(),
        mode,
        weights: inputs,
      );
      Navigator.pop<LedgerRow>(context, {
        if (widget.existing != null) 'id': widget.existing!['id'],
        'title': title.text.trim(),
        'amountMinor': total,
        'payer': payer,
        'mode': mode.name,
        'shares': shares,
        'weights': inputs,
        'date': widget.existing?['date'] ?? DateTime.now().toIso8601String(),
      });
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.existing == null ? 'Add shared expense' : 'Edit shared expense',
    ),
    content: SizedBox(
      width: 440,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: title,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Expense name'),
                validator: (v) => v!.trim().isEmpty ? 'Enter a name.' : null,
              ),
              TextFormField(
                controller: amount,
                decoration: InputDecoration(labelText: 'Amount ($currency)'),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: payer,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Paid by'),
                items: [
                  for (final person in members)
                    DropdownMenuItem(
                      value: person,
                      child: Text(person, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) => setState(() => payer = value ?? payer),
              ),
              DropdownButtonFormField<SplitMode>(
                initialValue: mode,
                decoration: const InputDecoration(labelText: 'Split method'),
                items: const [
                  DropdownMenuItem(
                    value: SplitMode.equal,
                    child: Text('Equally'),
                  ),
                  DropdownMenuItem(
                    value: SplitMode.percentage,
                    child: Text('By percentage'),
                  ),
                  DropdownMenuItem(
                    value: SplitMode.exact,
                    child: Text('By amount'),
                  ),
                ],
                onChanged: (value) {
                  if (value == null || value == mode) return;
                  setState(() {
                    mode = value;
                    for (final field in weights.values) {
                      field.clear();
                    }
                    error = null;
                  });
                },
              ),
              const SizedBox(height: 8),
              for (final person in members) ...[
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: selected.contains(person),
                  title: Text(person),
                  onChanged: (value) => setState(
                    () => value == true
                        ? selected.add(person)
                        : selected.remove(person),
                  ),
                ),
                if (selected.contains(person) && mode != SplitMode.equal)
                  TextFormField(
                    key: ValueKey(person),
                    controller: weights[person],
                    decoration: InputDecoration(
                      labelText:
                          '$person (${mode == SplitMode.percentage ? '%' : currency})',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
              ],
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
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
      FilledButton(onPressed: _save, child: const Text('Save expense')),
    ],
  );
}
