import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/ledger.dart';
import '../core/theme.dart';
import 'analytics.dart';
import 'cloud.dart';
import 'cloud_groups.dart';
import 'education_ai.dart';
import 'groups.dart';
import 'money_tools.dart';
import 'privacy_gate.dart';
import 'reports.dart';
import 'reminders.dart';
import 'transactions.dart';

typedef SyncedUser = User?;

class SpendShell extends StatefulWidget {
  const SpendShell({
    super.key,
    required this.ledger,
    required this.user,
    required this.onSignIn,
    this.prefs,
    this.cloudReady = false,
    this.syncWarning,
  });
  final Ledger ledger;
  final SyncedUser user;
  final VoidCallback onSignIn;
  final SharedPreferences? prefs;
  final bool cloudReady;
  final String? syncWarning;
  @override
  State<SpendShell> createState() => _SpendShellState();
}

class _SpendShellState extends State<SpendShell> {
  int tab = 0;
  late String currency = widget.prefs?.getString('currency') ?? 'INR';
  late bool hide = widget.prefs?.getBool('hide_balance') ?? false;
  Ledger get l => widget.ledger;
  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> toggleLock(bool value) async {
    final gate = SpendPrivacyGate.of(context);
    if (gate == null) return;
    try {
      final changed = await gate.setEnabled(value);
      if (!mounted) return;
      setState(() {});
      if (changed != value) message('Set up your device screen lock first.');
    } catch (_) {
      if (mounted) message('Device authentication is not available here.');
    }
  }

  void open(Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));
  Future<void> add() async {
    if (l.rows('wallets').isEmpty) {
      open(MoneyTools(ledger: l));
      return;
    }
    await showTransactionEditor(context, l);
  }

  @override
  Widget build(BuildContext context) {
    final page = switch (tab) {
      1 => TransactionsPage(ledger: l),
      2 => AnalyticsPage(ledger: l),
      3 => _Ask(
        ledger: l,
        user: widget.user,
        currency: currency,
        hideAmounts: hide,
        onSignIn: widget.onSignIn,
      ),
      4 => _profile(),
      _ => _home(),
    };
    return Scaffold(
      body: page,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (n) => setState(() => tab = n),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            label: 'Activity',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            label: 'Trends',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            label: 'Ask AI',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Widget _home() => ListenableBuilder(
    listenable: l,
    builder: (context, _) {
      final now = DateTime.now();
      final from = DateTime(now.year, now.month);
      final end = DateTime(now.year, now.month + 1);
      final money = l.totals(currency, from: from, until: end);
      final items = l.transactionsFor(currency);
      final categories = l.categoryExpenses(currency, from: from, until: end);
      final bySize = categories.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final profile = l.rows('profile').firstOrNull;
      final name = profile?['name']?.toString().trim() ?? '';
      String amount(int n) => hide ? '••••••' : formatMoney(n, currency);
      final colors = Theme.of(context).colorScheme;
      final t = Theme.of(context).textTheme;
      final month = MaterialLocalizations.of(context).formatMonthYear(now);
      return Scaffold(
        appBar: AppBar(
          title: const Row(
            children: [
              SpendMark(size: 34),
              SizedBox(width: 9),
              Text('SpendSense AI'),
            ],
          ),
          actions: [
            IconButton(
              tooltip: hide ? 'Show balances' : 'Hide balances',
              onPressed: () {
                setState(() => hide = !hide);
                widget.prefs?.setBool('hide_balance', hide);
              },
              icon: Icon(
                hide
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Currency view',
              initialValue: currency,
              onSelected: (v) {
                setState(() => currency = v);
                widget.prefs?.setString('currency', v);
              },
              itemBuilder: (_) => [
                for (final c in {
                  'INR',
                  'USD',
                  'EUR',
                  'GBP',
                  ...l.rows('wallets').map((row) => row['currency'].toString()),
                })
                  PopupMenuItem(value: c, child: Text(c)),
              ],
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: add,
          icon: const Icon(Icons.add),
          label: Text(
            l.rows('wallets').isEmpty ? 'Add wallet' : 'Add transaction',
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 95),
          children: [
            Text(
              name.isEmpty ? 'Your money, at a glance' : 'Hi, $name',
              style: t.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              '$month  ·  $currency',
              style: t.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            SpendPanel(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'WALLET BALANCE',
                    style: TextStyle(
                      color: gold,
                      fontSize: 11,
                      letterSpacing: 1.7,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    amount(l.balanceMinor(currency)),
                    style: t.headlineLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.9,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: _stat(
                          'Income',
                          amount(money.incomeMinor),
                          const Color(0xfff4e7dd),
                        ),
                      ),
                      Expanded(
                        child: _stat(
                          'Spent',
                          amount(money.expenseMinor),
                          accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 13),
                  const Divider(color: Color(0xff513123), height: 1),
                  const SizedBox(height: 12),
                  Text(
                    'Monthly net  ${amount(money.incomeMinor - money.expenseMinor)}',
                    style: const TextStyle(
                      color: Color(0xffd8b8a5),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.syncWarning != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(widget.syncWarning!),
              ),
            const SizedBox(height: 18),
            Text('Money tools', style: t.titleLarge),
            const SizedBox(height: 10),
            _ToolsGrid(
              children: [
                _pill(
                  Icons.account_balance_wallet_outlined,
                  'Wallets',
                  () => open(MoneyTools(ledger: l, initialTab: 0)),
                ),
                _pill(
                  Icons.pie_chart_outline,
                  'Budgets',
                  () => open(MoneyTools(ledger: l, initialTab: 1)),
                ),
                _pill(
                  Icons.flag_outlined,
                  'Goals',
                  () => open(MoneyTools(ledger: l, initialTab: 2)),
                ),
                _pill(
                  Icons.event_repeat_outlined,
                  'Bills',
                  () => open(MoneyTools(ledger: l, initialTab: 3)),
                ),
                _pill(
                  Icons.group_outlined,
                  'Split',
                  () => open(
                    GroupsPage(ledger: l, cloudReady: widget.cloudReady),
                  ),
                ),
                if (widget.user?.emailVerified == true)
                  _pill(
                    Icons.cloud_outlined,
                    'Shared groups',
                    () => open(const CloudGroupsPage()),
                  ),
                _pill(
                  Icons.picture_as_pdf_outlined,
                  'Reports',
                  () => open(ReportsPage(ledger: l)),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text('Top spending categories', style: t.titleLarge),
            const SizedBox(height: 12),
            if (bySize.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.insights_outlined),
                  title: Text('No expenses this month'),
                  subtitle: Text(
                    'Categories will appear after you add expenses.',
                  ),
                ),
              )
            else
              for (final row in bySize.take(3))
                Card(
                  child: ListTile(
                    title: Text(row.key),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: LinearProgressIndicator(
                        value: money.expenseMinor == 0
                            ? 0
                            : row.value / money.expenseMinor,
                      ),
                    ),
                    trailing: Text(amount(row.value)),
                  ),
                ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: Text('Recent activity', style: t.titleLarge)),
                TextButton(
                  onPressed: () => setState(() => tab = 1),
                  child: const Text('View all'),
                ),
              ],
            ),
            if (items.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.receipt_long_outlined),
                  title: Text('Nothing recorded yet'),
                  subtitle: Text('Add your own income, expenses or transfers.'),
                ),
              )
            else
              for (final item in items.take(5))
                Card(
                  child: ListTile(
                    leading: Icon(
                      item['type'] == 'income'
                          ? Icons.south_west
                          : item['type'] == 'transfer'
                          ? Icons.swap_horiz
                          : Icons.north_east,
                    ),
                    title: Text(item['title']?.toString() ?? 'Transaction'),
                    subtitle: Text(
                      item['category']?.toString() ?? item['type'].toString(),
                    ),
                    trailing: Text(
                      amount((item['amountMinor'] as num?)?.toInt() ?? 0),
                    ),
                  ),
                ),
          ],
        ),
      );
    },
  );
  Widget _stat(String title, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: const TextStyle(color: Colors.white70)),
      const SizedBox(height: 3),
      Text(
        value,
        style: TextStyle(
          color: color,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
  Widget _pill(IconData icon, String label, VoidCallback action) =>
      _ToolTile(icon: icon, title: label, open: action);

  Widget _profile() => ListenableBuilder(
    listenable: l,
    builder: (context, _) {
      final profile = l.rows('profile').firstOrNull;
      final user = widget.user;
      return Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const SpendMark(size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              profile?['name']?.toString() ??
                                  user?.displayName ??
                                  'Your profile',
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              user?.email ?? 'Device-only workspace',
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 13,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Edit profile',
                      onPressed: () => editProfile(profile),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ],
                ),
              ),
            ),
            if (user == null)
              ListTile(
                leading: const Icon(Icons.login),
                title: const Text('Sign in to sync'),
                subtitle: Text(
                  widget.cloudReady
                      ? 'Use your Firebase account.'
                      : 'Firebase setup is required for cloud sign-in.',
                ),
                onTap: widget.onSignIn,
              ),
            if (user != null && !user.emailVerified)
              ListTile(
                leading: const Icon(Icons.mark_email_unread_outlined),
                title: const Text('Verify email'),
                subtitle: const Text(
                  'Open the verification email, then tap here to refresh.',
                ),
                onTap: () async {
                  try {
                    final ok = await SpendCloud.refreshVerification();
                    if (mounted)
                      message(
                        ok ? 'Email verified.' : 'Email is not verified yet.',
                      );
                  } catch (_) {
                    if (mounted) message('Could not refresh your account.');
                  }
                },
              ),
            if (user != null && !user.emailVerified)
              ListTile(
                leading: const Icon(Icons.forward_to_inbox),
                title: const Text('Resend verification email'),
                onTap: () async {
                  try {
                    await user.sendEmailVerification();
                    if (mounted) message('Verification email sent.');
                  } catch (_) {
                    if (mounted)
                      message('Could not send another email. Try again later.');
                  }
                },
              ),
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Device lock'),
              subtitle: const Text(
                'Use your device’s available biometric or screen lock.',
              ),
              value: SpendPrivacyGate.of(context)?.enabled ?? false,
              onChanged: toggleLock,
            ),
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: const Text('Reminders'),
              onTap: () => open(RemindersPage(ledger: l)),
            ),
            ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: const Text('Import or export records'),
              onTap: () => open(ReportsPage(ledger: l)),
            ),
            if (user != null)
              ListTile(
                leading: const Icon(Icons.sync),
                title: Text(
                  l.pendingSync == 0
                      ? 'Cloud sync'
                      : '${l.pendingSync} pending changes',
                ),
                subtitle: Text(
                  l.syncError ??
                      widget.syncWarning ??
                      'Private to your Firebase account.',
                ),
                onTap: l.sync,
              ),
            const ListTile(
              leading: Icon(Icons.shield_outlined),
              title: Text('Privacy'),
              subtitle: Text(
                'No bank login, UPI PIN or card security code is needed. AI is optional and sends category totals and your question only when requested.',
              ),
            ),
            if (user != null)
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Sign out'),
                onTap: () async {
                  try {
                    await FirebaseAuth.instance.signOut();
                  } catch (_) {
                    if (mounted) message('Sign out failed. Try again.');
                  }
                },
              ),
            if (user != null)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Delete account'),
                subtitle: const Text(
                  'Requires recent authentication and the deployed deletion function.',
                ),
                onTap: deleteAccount,
              ),
          ],
        ),
      );
    },
  );
  Future<void> editProfile(Map<String, dynamic>? profile) async {
    var name = profile?['name']?.toString() ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Edit profile'),
        content: TextFormField(
          initialValue: name,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Display name'),
          onChanged: (v) => name = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, name.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty || !mounted) return;
    try {
      await l.upsert('profile', {'id': 'profile', 'name': result});
    } catch (_) {
      if (mounted) message('Could not save your profile.');
    }
  }

  Future<void> deleteAccount() async {
    var password = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Permanently delete cloud account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This deletes your cloud account and synced records. Export anything you want to keep first.',
            ),
            const SizedBox(height: 10),
            TextField(
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Password'),
              onChanged: (v) => password = v,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, password),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty || !mounted) return;
    try {
      await SpendCloud.deleteAccount(result);
    } catch (e) {
      if (mounted)
        message(
          'Could not delete account. Check your password and cloud setup.',
        );
    }
  }
}

class _Ask extends StatefulWidget {
  const _Ask({
    required this.ledger,
    required this.user,
    required this.currency,
    required this.onSignIn,
    required this.hideAmounts,
  });
  final Ledger ledger;
  final SyncedUser user;
  final String currency;
  final VoidCallback onSignIn;
  final bool hideAmounts;
  @override
  State<_Ask> createState() => _AskState();
}

class _AskState extends State<_Ask> {
  final input = TextEditingController();
  String? answer, error;
  bool working = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> ask() async {
    final words = input.text.trim();
    if (working || words.length < 3) return;
    final now = DateTime.now(), c = widget.currency, l = widget.ledger;
    final start = DateTime(now.year, now.month),
        end = DateTime(now.year, now.month + 1),
        prior = DateTime(now.year, now.month - 1);
    final curr = l.totals(c, from: start, until: end),
        prev = l.totals(c, from: prior, until: start);
    final local = widget.hideAmounts
        ? 'On-device summary: amounts hidden.'
        : 'On-device summary ($c): expenses this month '
              '${formatMoney(curr.expenseMinor, c)}; '
              'last month ${formatMoney(prev.expenseMinor, c)}.';
    setState(() {
      working = true;
      error = null;
      answer = local;
    });
    try {
      final guidance = await SpendCloud.insights(
        SpendEducationTopic.classifyLocally(words),
      );
      final next = '$local\n\nGemini general guidance: $guidance';

      if (!mounted) return;
      setState(() => answer = next);
      await l.upsert('localAiHistory', {
        'question': words,
        'answer': 'Gemini general guidance: $guidance',
        'date': now.toIso8601String(),
      });
    } catch (e) {
      if (mounted)
        setState(
          () => error = e is SpendCloudError
              ? e.toString()
              : 'Could not reach the assistant. Try again later.',
        );
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final permitted = widget.user?.emailVerified == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Ask SpendSense')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(19),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.auto_awesome, color: accent, size: 32),
                  const SizedBox(height: 9),
                  Text(
                    'Make sense of your spending',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your totals stay on-device. Gemini offers general guidance.',
                  ),
                ],
              ),
            ),
          ),
          if (!permitted)
            Card(
              child: ListTile(
                leading: const Icon(Icons.lock_outline),
                title: Text(
                  widget.user == null
                      ? 'Sign in to use AI'
                      : 'Verify your email to use AI',
                ),
                subtitle: const Text(
                  'The tracker and charts still work without AI.',
                ),
                onTap: widget.user == null ? widget.onSignIn : null,
              ),
            ),
          const SizedBox(height: 10),
          TextField(
            controller: input,
            maxLength: 450,
            maxLines: 3,
            enabled: permitted && !working,
            decoration: const InputDecoration(
              hintText: 'How does my spending compare with last month?',
            ),
          ),
          FilledButton.icon(
            onPressed: permitted && !working ? ask : null,
            icon: Icon(working ? Icons.hourglass_top : Icons.auto_awesome),
            label: Text(working ? 'Analyzing…' : 'Ask AI'),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (answer != null) const SizedBox(height: 12),
          if (answer != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  answer!
                      .replaceAll(RegExp(r'^#{1,6}[ \t]+', multiLine: true), '')
                      .replaceAll('**', '')
                      .replaceAll('__', '')
                      .replaceAll(
                        RegExp(
                          r'^[ \t]*[-*+][ \t]+\[[ xX]\][ \t]*',
                          multiLine: true,
                        ),
                        '• ',
                      )
                      .replaceAll(
                        RegExp(r'^[ \t]*[-*+][ \t]+', multiLine: true),
                        '• ',
                      ),
                ),
              ),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Only a preset educational topic is sent to Gemini. Your question and financial records stay on this device. Informational only, not financial advice.',
            ),
          ),
          if (widget.ledger.rows('localAiHistory').isNotEmpty)
            Text(
              'Previous answers',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          for (final row in widget.ledger.rows('localAiHistory').take(20))
            ListTile(
              title: Text(row['question']?.toString() ?? ''),
              trailing: const Icon(Icons.history),
              onTap: () => setState(() => answer = row['answer']?.toString()),
            ),
        ],
      ),
    );
  }
}

class _ToolsGrid extends StatelessWidget {
  const _ToolsGrid({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final textScale = MediaQuery.textScalerOf(context).scale(13) / 13;
      final columns = constraints.maxWidth >= 330 && textScale <= 1.3 ? 3 : 2;
      final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    required this.icon,
    required this.title,
    required this.open,
  });
  final IconData icon;
  final String title;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = BorderRadius.circular(16);
    return Material(
      shape: RoundedRectangleBorder(
        borderRadius: border,
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      color: theme.colorScheme.surfaceContainerLow,
      child: InkWell(
        borderRadius: border,
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 31,
                height: 31,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: theme.colorScheme.primary, size: 17),
              ),
              const SizedBox(height: 7),
              Text(title, style: theme.textTheme.labelLarge),
            ],
          ),
        ),
      ),
    );
  }
}
