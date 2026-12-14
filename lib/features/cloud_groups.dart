import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ledger.dart';

Future<void> _groupCall(
  BuildContext context,
  String name,
  Map<String, dynamic> data,
) async {
  final bars = ScaffoldMessenger.of(context);
  try {
    await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable(name)
        .call<Map<String, dynamic>>(data);
  } on FirebaseFunctionsException catch (e) {
    bars.showSnackBar(
      SnackBar(
        content: Text(
          e.code == 'not-found' && !{'joinExpenseGroup'}.contains(name)
              ? 'The group service was not found. Check Firebase deployment.'
              : e.message ?? 'Could not complete the group action.',
        ),
      ),
    );
  } catch (_) {
    bars.showSnackBar(
      const SnackBar(content: Text('Could not complete the group action.')),
    );
  }
}

String _requestId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class CloudGroupsPage extends StatelessWidget {
  const CloudGroupsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final user = Firebase.apps.isEmpty
        ? null
        : FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Shared groups')),
      body: user == null || !user.emailVerified
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Sign in and verify your email to sync shared expenses.',
                ),
              ),
            )
          : _CloudGroupList(user: user),
    );
  }
}

class _CloudGroupList extends StatelessWidget {
  const _CloudGroupList({required this.user});
  final User user;
  static const currencies = [
    'INR',
    'USD',
    'EUR',
    'GBP',
    'JPY',
    'AUD',
    'CAD',
    'AED',
    'SGD',
  ];
  Future<void> _form(BuildContext context, {required bool join}) async {
    final value = TextEditingController();
    String currency = 'INR';
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(join ? 'Join a group' : 'Create a group'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: value,
                decoration: InputDecoration(
                  labelText: join ? 'Invite code' : 'Group name',
                ),
                maxLength: join ? 14 : 60,
              ),
              if (!join)
                DropdownButtonFormField<String>(
                  initialValue: currency,
                  decoration: const InputDecoration(labelText: 'Currency'),
                  items: [
                    for (final c in currencies)
                      DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) => setState(() => currency = v ?? 'INR'),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final v = value.text.trim();
                if (join
                    ? !RegExp(r'^[0-9A-Fa-f]{14}$').hasMatch(v)
                    : v.length < 2)
                  return;
                Navigator.pop(context, {
                  if (join) 'invite': v else 'name': v,
                  if (!join) 'currency': currency,
                  'nickname': user.displayName ?? 'Member',
                });
              },
              child: Text(join ? 'Join' : 'Create'),
            ),
          ],
        ),
      ),
    );
    value.dispose();
    if (result != null && context.mounted)
      await _groupCall(
        context,
        join ? 'joinExpenseGroup' : 'createExpenseGroup',
        result,
      );
  }

  @override
  Widget build(BuildContext context) {
    final groups = FirebaseFirestore.instance
        .collection('expenseGroups')
        .where('memberIds', arrayContains: user.uid)
        .limit(100);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _form(context, join: false),
                icon: const Icon(Icons.add),
                label: const Text('Create group'),
              ),
              OutlinedButton(
                onPressed: () => _form(context, join: true),
                child: const Text('Join with code'),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Groups share names and balances with members. Settlements record payments; they never send money.',
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: groups.snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError)
                return const Center(
                  child: Text(
                    'Could not load groups. Check the Firestore rules and connection.',
                  ),
                );
              if (!snapshot.hasData)
                return const Center(child: CircularProgressIndicator());
              final rows = snapshot.data!.docs;
              if (rows.isEmpty)
                return const Center(child: Text('No shared groups yet.'));
              return ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final row = rows[i];
                  return ListTile(
                    leading: const Icon(Icons.group_outlined),
                    title: Text('${row['name']}'),
                    subtitle: Text(
                      '${row['currency']} · ${(row['memberIds'] as List).length} members',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            _GroupDetails(ref: row.reference, uid: user.uid),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _GroupDetails extends StatelessWidget {
  const _GroupDetails({required this.ref, required this.uid});
  final DocumentReference<Map<String, dynamic>> ref;
  final String uid;
  Future<void> _form(
    BuildContext context, {
    required String currency,
    required Map<String, dynamic> labels,
    required Map<String, dynamic> balances,
    bool settlement = false,
  }) async {
    final recipients = settlement
        ? labels.keys
              .where((m) => m != uid && (balances[m] as num? ?? 0) > 0)
              .toList()
        : labels.keys.toList();
    if (recipients.isEmpty) return;
    final title = TextEditingController(), amount = TextEditingController();
    final fields = {for (final m in recipients) m: TextEditingController()};
    String payer = settlement ? recipients.first : uid;
    String mode = 'equal';
    final included = recipients.toSet();
    String? issue;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(settlement ? 'Record settlement' : 'Add shared expense'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!settlement)
                  TextField(
                    controller: title,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Expense title',
                    ),
                  ),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: 'Amount ($currency)'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: payer,
                  decoration: InputDecoration(
                    labelText: settlement ? 'Paid to' : 'Paid by',
                  ),
                  isExpanded: true,
                  items: [
                    for (final m in recipients)
                      DropdownMenuItem(
                        value: m,
                        child: Text(
                          '${labels[m]}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => payer = v ?? payer),
                ),
                if (!settlement) ...[
                  DropdownButtonFormField<String>(
                    initialValue: mode,
                    decoration: const InputDecoration(
                      labelText: 'Split method',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'equal', child: Text('Equal')),
                      DropdownMenuItem(
                        value: 'percent',
                        child: Text('Percentage'),
                      ),
                      DropdownMenuItem(
                        value: 'custom',
                        child: Text('Custom amount'),
                      ),
                    ],
                    onChanged: (v) => setState(() => mode = v ?? mode),
                  ),
                  for (final m in recipients) ...[
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${labels[m]}'),
                      value: included.contains(m),
                      onChanged: (v) => setState(
                        () => v == true ? included.add(m) : included.remove(m),
                      ),
                    ),
                    if (mode != 'equal' && included.contains(m))
                      TextField(
                        controller: fields[m],
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: mode == 'percent'
                              ? 'Share %'
                              : 'Share ($currency)',
                        ),
                      ),
                  ],
                ],
                if (issue != null)
                  Text(
                    issue!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final total = parseMinor(amount.text, currency: currency);
                  if (total <= 0 || total > 1000000000000)
                    throw const FormatException('Enter a valid amount.');
                  if (settlement) {
                    if (total > -(balances[uid] as num? ?? 0) ||
                        total > (balances[payer] as num? ?? 0))
                      throw const FormatException(
                        'Amount exceeds the current balances.',
                      );
                    Navigator.pop(context, {
                      'invite': ref.id,
                      'requestId': _requestId(),
                      'to': payer,
                      'amountMinor': total,
                    });
                  } else {
                    if (title.text.trim().isEmpty || included.length < 2)
                      throw const FormatException(
                        'Enter a title and pick at least two members.',
                      );
                    final shares = <String, int>{};
                    if (mode != 'equal') {
                      for (final m in included) {
                        shares[m] = parseMinor(
                          fields[m]!.text,
                          currency: mode == 'percent' ? 'INR' : currency,
                        );
                      }
                      if (shares.values.fold(0, (a, b) => a + b) !=
                          (mode == 'percent' ? 10000 : total))
                        throw FormatException(
                          mode == 'percent'
                              ? 'Percentages must total 100%.'
                              : 'Shares must total the expense amount.',
                        );
                    }
                    Navigator.pop(context, {
                      'invite': ref.id,
                      'requestId': _requestId(),
                      'title': title.text.trim(),
                      'payer': payer,
                      'amountMinor': total,
                      'members': included.toList(),
                      'mode': mode,
                      'allocations': shares,
                    });
                  }
                } on FormatException catch (e) {
                  setState(() => issue = e.message);
                } catch (_) {
                  setState(() => issue = 'Check the amount and each split.');
                }
              },
              child: const Text('Record'),
            ),
          ],
        ),
      ),
    );
    title.dispose();
    amount.dispose();
    for (final f in fields.values) {
      f.dispose();
    }
    if (result != null && context.mounted)
      await _groupCall(
        context,
        settlement ? 'settleGroupBalance' : 'addSharedExpense',
        result,
      );
  }

  @override
  Widget build(
    BuildContext context,
  ) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    stream: ref.snapshots(),
    builder: (context, snapshot) {
      final data = snapshot.data?.data();
      if (data == null)
        return Scaffold(
          appBar: AppBar(title: const Text('Shared group')),
          body: Center(
            child: snapshot.hasError
                ? const Text('Group unavailable.')
                : const CircularProgressIndicator(),
          ),
        );
      final currency = data['currency'] as String;
      final labels = Map<String, dynamic>.from(data['labels'] as Map);
      final activeIds = Set<String>.from(data['memberIds'] as List);
      final activeLabels = Map<String, dynamic>.fromEntries(
        labels.entries.where((entry) => activeIds.contains(entry.key)),
      );
      final balances = Map<String, dynamic>.from(data['balances'] as Map);
      return Scaffold(
        appBar: AppBar(title: Text('${data['name']}')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SelectableText('Invite code: ${ref.id}'),
            const SizedBox(height: 10),
            Text(
              'Total shared · ${formatMoney((data['totalMinor'] as num? ?? 0).toInt(), currency)}',
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: activeLabels.length < 2
                      ? null
                      : () => _form(
                          context,
                          currency: currency,
                          labels: activeLabels,
                          balances: balances,
                        ),
                  icon: const Icon(Icons.add),
                  label: const Text('Add expense'),
                ),
                OutlinedButton(
                  onPressed: (balances[uid] as num? ?? 0) >= 0
                      ? null
                      : () => _form(
                          context,
                          currency: currency,
                          labels: activeLabels,
                          balances: balances,
                          settlement: true,
                        ),
                  child: const Text('Record settlement'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text('Net balances', style: Theme.of(context).textTheme.titleLarge),
            for (final m in labels.keys)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${labels[m]}'),
                subtitle: Text(m == uid ? 'You' : 'Group member'),
                trailing: Text(
                  _balance((balances[m] as num? ?? 0).toInt(), currency),
                ),
              ),
            _history(
              context,
              ref.collection('expenses'),
              labels,
              currency,
              false,
            ),
            _history(
              context,
              ref.collection('settlements'),
              labels,
              currency,
              true,
            ),
          ],
        ),
      );
    },
  );
  String _balance(int value, String currency) => value == 0
      ? 'Settled'
      : value < 0
      ? 'Owes ${formatMoney(-value, currency)}'
      : 'Gets ${formatMoney(value, currency)}';
  Widget _history(
    BuildContext context,
    CollectionReference<Map<String, dynamic>> collection,
    Map<String, dynamic> labels,
    String currency,
    bool settle,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 14),
      Text(
        settle ? 'Settlements' : 'Shared expenses',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: collection
            .orderBy('createdAt', descending: true)
            .limit(50)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('Could not load history.');
          if (!snapshot.hasData) return const LinearProgressIndicator();
          if (snapshot.data!.docs.isEmpty)
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No records yet.'),
            );
          return Column(
            children: [
              for (final item in snapshot.data!.docs)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    settle
                        ? '${labels[item['from']] ?? 'Former member'} → ${labels[item['to']] ?? 'Former member'}'
                        : '${item['title']}',
                  ),
                  subtitle: settle
                      ? null
                      : Text(
                          'Paid by ${labels[item['payer']] ?? 'Former member'}',
                        ),
                  trailing: Text(
                    formatMoney((item['amountMinor'] as num).toInt(), currency),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}
