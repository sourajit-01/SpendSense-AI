import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import '../core/ledger.dart';
import 'money_tools.dart' show nextOccurrence;

typedef ReminderSlot = ({int id, DateTime when, bool bill});
const _dailyBase = 39000;
const _billBase = 39032;
const _days = 28;

/// Group bills sharing a due day into one privacy-safe notification.
List<ReminderSlot> planReminders({
  required DateTime now,
  required bool daily,
  required bool bills,
  required Iterable<LedgerRow> recurring,
  required Iterable<LedgerRow> transactions,
}) {
  final result = <ReminderSlot>[];
  if (daily) {
    for (var i = 0; i < _days; i++) {
      final when = DateTime(now.year, now.month, now.day + i, 19);
      if (when.isAfter(now))
        result.add((id: _dailyBase + i, when: when, bill: false));
    }
  }
  if (bills) {
    final days = <DateTime>{};
    final today = DateTime(now.year, now.month, now.day);
    final lastDay = DateTime(now.year, now.month, now.day + _days);
    for (final record in recurring) {
      if (record['paused'] == true) continue;
      final due = nextOccurrence(record, transactions);
      if (due == null) continue;
      final date = due.isBefore(today) ? today : due;
      var when = DateTime(date.year, date.month, date.day, 9);
      if (!when.isAfter(now))
        when = DateTime(now.year, now.month, now.day + 1, 9);
      if (when.isBefore(lastDay)) days.add(when);
    }
    final sorted = days.toList()..sort();
    for (var i = 0; i < sorted.length; i++) {
      result.add((id: _billBase + i, when: sorted[i], bill: true));
    }
  }
  return result;
}

class SpendReminders {
  SpendReminders._();
  static final instance = SpendReminders._();
  final _plugin = FlutterLocalNotificationsPlugin();
  final _settings = SharedPreferencesAsync();
  Future<void>? _init;
  Future<void> _queue = Future.value();

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  String _key(String scope, String type) => 'spendsense.reminders.$scope.$type';

  Future<(bool, bool)> read(String scope) async => (
    await _settings.getBool(_key(scope, 'daily')) ?? false,
    await _settings.getBool(_key(scope, 'bills')) ?? false,
  );

  Future<void> _initialize() async {
    zones.initializeTimeZones();
    final ready = await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_study'),
      ),
    );
    if (ready == false) throw StateError('Could not initialize reminders.');
  }

  Future<void> _ready() async {
    if (!supported)
      throw StateError('This build supports reminders on Android.');
    try {
      await (_init ??= _initialize());
    } catch (_) {
      _init = null;
      rethrow;
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<void> apply(
    Ledger ledger, {
    required bool daily,
    required bool bills,
  }) {
    // Serializes repeated taps and changes across profiles.
    final work = _queue.then((_) => _apply(ledger, daily, bills));
    _queue = work.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return work;
  }

  Future<void> _apply(Ledger ledger, bool daily, bool bills) async {
    await _ready();
    if (daily || bills) {
      final permitted =
          await _android?.areNotificationsEnabled() == true ||
          await _android?.requestNotificationsPermission() == true;
      if (!permitted) {
        throw StateError(
          'Allow notifications in Android settings and try again.',
        );
      }
    }
    for (final pending in await _plugin.pendingNotificationRequests()) {
      if (pending.id >= _dailyBase && pending.id < _billBase + _days) {
        await _plugin.cancel(id: pending.id);
      }
    }
    final slots = planReminders(
      now: DateTime.now(),
      daily: daily,
      bills: bills,
      recurring: ledger.rows('recurring'),
      transactions: ledger.rows('transactions'),
    );
    try {
      for (final item in slots) {
        await _plugin.zonedSchedule(
          id: item.id,
          title: item.bill ? 'Bill reminder' : 'Daily expense check-in',
          body: 'Open SpendSense AI when you’re ready.',
          scheduledDate: tz.TZDateTime.from(item.when.toUtc(), tz.UTC),
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'spendsense_reminders',
              'SpendSense reminders',
              channelDescription: 'Optional private reminders',
              visibility: NotificationVisibility.private,
              importance: Importance.defaultImportance,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (_) {
      // Avoid claiming successful registration after a partial OS failure.
      for (final item in slots) {
        await _plugin.cancel(id: item.id);
      }
      await _settings.setBool(_key(ledger.scope, 'daily'), false);
      await _settings.setBool(_key(ledger.scope, 'bills'), false);
      rethrow;
    }
    await _settings.setBool(_key(ledger.scope, 'daily'), daily);
    await _settings.setBool(_key(ledger.scope, 'bills'), bills);
  }
}

class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key, required this.ledger});
  final Ledger ledger;
  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  final service = SpendReminders.instance;
  bool daily = false;
  bool bills = false;
  bool busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final flags = await service.read(widget.ledger.scope);
      if (mounted)
        setState(() {
          daily = flags.$1;
          bills = flags.$2;
        });
    } catch (_) {
      if (mounted) _message('Could not load reminder settings.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _apply() async {
    setState(() => busy = true);
    try {
      await service.apply(widget.ledger, daily: daily, bills: bills);
      if (mounted)
        _message(
          daily || bills
              ? 'Reminder schedule refreshed.'
              : 'Reminders cancelled.',
        );
    } catch (error) {
      if (mounted)
        _message(
          error is StateError
              ? error.message.toString()
              : 'Could not schedule reminders. Check Android settings.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = service.supported && !busy;
    return Scaffold(
      appBar: AppBar(title: const Text('Reminders')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Private on-device alerts'),
            subtitle: Text(
              'Alerts never display balances, merchants, or amounts. Android may deliver them later in battery-saving mode.',
            ),
          ),
          SwitchListTile(
            title: const Text('Daily expense check-in'),
            subtitle: const Text('Around 7 PM for the next 28 days.'),
            value: daily,
            onChanged: active ? (value) => setState(() => daily = value) : null,
          ),
          SwitchListTile(
            title: const Text('Upcoming bills'),
            subtitle: const Text(
              'Around 9 AM on upcoming unpaid due dates. Paused bills are skipped.',
            ),
            value: bills,
            onChanged: active ? (value) => setState(() => bills = value) : null,
          ),
          Text(
            service.supported
                ? 'Tap Save after changing bills or travelling to another time zone. Refresh monthly to keep alerts scheduled.'
                : 'Scheduled reminders are only available on Android in this build.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: active ? _apply : null,
            label: Text(busy ? 'Working…' : 'Save reminder settings'),
            icon: const Icon(Icons.notifications_outlined),
          ),
        ],
      ),
    );
  }
}
