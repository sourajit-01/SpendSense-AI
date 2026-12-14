import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

typedef LedgerRow = Map<String, dynamic>;
typedef LedgerCloudWrite = Future<void> Function(LedgerRow record);

const _maxMinor = 999999999999;
const _zeroDecimals = {
  'BIF',
  'CLP',
  'DJF',
  'GNF',
  'ISK',
  'JPY',
  'KMF',
  'KRW',
  'PYG',
  'RWF',
  'UGX',
  'VND',
  'VUV',
  'XAF',
  'XOF',
  'XPF',
};
const _threeDecimals = {'BHD', 'IQD', 'JOD', 'KWD', 'LYD', 'OMR', 'TND'};
const _symbols = {'INR': '₹', 'USD': r'$', 'EUR': '€', 'GBP': '£', 'JPY': '¥'};

int currencyDecimals(String currency) => _zeroDecimals.contains(currency)
    ? 0
    : _threeDecimals.contains(currency)
    ? 3
    : currency == 'CLF' || currency == 'UYW'
    ? 4
    : 2;

int _factor(int decimals) => switch (decimals) {
  0 => 1,
  2 => 100,
  3 => 1000,
  4 => 10000,
  _ => throw ArgumentError.value(decimals),
};

/// Parses a decimal string without ever converting through a binary float.
/// Allows signed amounts for opening balances, not transaction entries.
int parseMinor(String input, {String currency = 'INR'}) {
  final decimals = currencyDecimals(currency.toUpperCase());
  final raw = input.trim();
  final match = RegExp(r'^([+-]?)([0-9]+)(?:\.([0-9]+))?$').firstMatch(raw);
  final fractional = match?.group(3) ?? '';
  if (match == null || fractional.length > decimals) {
    throw FormatException(
      decimals == 0
          ? 'Enter whole currency units.'
          : 'Enter up to $decimals decimal places.',
    );
  }
  final whole = int.tryParse(match.group(2)!);
  final factor = _factor(decimals);
  if (whole == null || whole > _maxMinor ~/ factor) {
    throw const FormatException('Amount is too large.');
  }
  final fraction = fractional.isEmpty
      ? 0
      : int.parse(fractional.padRight(decimals, '0'));
  final minor = whole * factor + fraction;
  if (minor > _maxMinor) throw const FormatException('Amount is too large.');
  return match.group(1) == '-' ? -minor : minor;
}

String formatMoney(int minor, String currency) {
  final code = currency.trim().toUpperCase();
  final decimals = currencyDecimals(code);
  final factor = _factor(decimals);
  final magnitude = BigInt.from(minor).abs();
  final base = BigInt.from(factor);
  final integer = (magnitude ~/ base).toString();
  final trailing = (magnitude % base).toString().padLeft(decimals, '0');
  final leading = _group(integer, indian: code == 'INR');
  final symbol = _symbols[code] ?? '$code ';
  return '${minor < 0 ? '−' : ''}$symbol$leading${decimals == 0 ? '' : '.$trailing'}';
}

String _group(String integer, {required bool indian}) {
  if (integer.length < 4) return integer;
  final chunks = <String>[integer.substring(integer.length - 3)];
  var value = integer.substring(0, integer.length - 3);
  final interval = indian ? 2 : 3;
  while (value.length > interval) {
    chunks.add(value.substring(value.length - interval));
    value = value.substring(0, value.length - interval);
  }
  chunks.add(value);
  return chunks.reversed.join(',');
}

class _Record {
  const _Record(
    this.collection,
    this.id,
    this.updatedAt,
    this.data, {
    this.removed = false,
    this.dirty = false,
  });

  final String collection, id;
  final int updatedAt;
  final LedgerRow data;
  final bool removed, dirty;
  String get key => '${collection}_$id';

  LedgerRow wire() {
    final safe = _clone(data);
    // Receipt files live on this device unless the user explicitly uploads.
    safe.remove('receiptPath');
    safe.remove('localReceiptPath');
    safe.remove('localPath');
    return {
      'key': key,
      'collection': collection,
      'id': id,
      'data': safe,
      'updatedAt': updatedAt,
      'removed': removed,
    };
  }

  _Record clean() => _Record(collection, id, updatedAt, data, removed: removed);
}

LedgerRow _clone(Map input) =>
    (jsonDecode(jsonEncode(input)) as Map).cast<String, dynamic>();

class Ledger extends ChangeNotifier {
  Ledger({this.db, this.scope = 'guest', this.writeCloud});

  final Database? db;
  final String scope;
  final LedgerCloudWrite? writeCloud;
  final _records = <(String, String), _Record>{};
  final _random = Random.secure();
  Future<void> _mutations = Future.value();
  Future<void>? _syncInFlight;
  Timer? _retryTimer;
  int _retryDelay = 3;
  int _stamp = 0;
  bool _closed = false;
  String? syncError;

  bool get cloudEnabled => writeCloud != null;
  int get pendingSync => _records.values.where((record) => record.dirty).length;

  static Future<Database> open() async => openDatabase(
    '${await getDatabasesPath()}/spendsense.sqlite',
    version: 1,
    onCreate: (db, _) => db.execute('''CREATE TABLE ledger_records (
      scope TEXT NOT NULL, collection TEXT NOT NULL, id TEXT NOT NULL,
      data TEXT NOT NULL, updated_at INTEGER NOT NULL,
      removed INTEGER NOT NULL, dirty INTEGER NOT NULL,
      PRIMARY KEY (scope, collection, id)
    )'''),
  );

  Future<void> _enqueue(Future<void> Function() work) {
    final next = _mutations.then((_) async {
      if (!_closed) await work();
    });
    _mutations = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> load() => _enqueue(() async {
    final stored = await db?.query(
      'ledger_records',
      where: 'scope = ?',
      whereArgs: [scope],
    );
    for (final row in stored ?? <Map<String, Object?>>[]) {
      final record = _Record(
        row['collection']! as String,
        row['id']! as String,
        row['updated_at']! as int,
        (jsonDecode(row['data']! as String) as Map).cast<String, dynamic>(),
        removed: row['removed'] == 1,
        dirty: row['dirty'] == 1,
      );
      _stamp = max(_stamp, record.updatedAt);
      _records[(record.collection, record.id)] = record;
    }
    _emit();
  });

  List<LedgerRow> rows(String collection) {
    final sorted =
        _records.values
            .where((r) => r.collection == collection && !r.removed)
            .toList()
          ..sort((a, b) {
            final order = b.updatedAt.compareTo(a.updatedAt);
            return order == 0 ? a.id.compareTo(b.id) : order;
          });
    return sorted.map((r) => {..._clone(r.data), 'id': r.id}).toList();
  }

  LedgerRow? row(String collection, String id) {
    final record = _records[(collection, id)];
    return record == null || record.removed
        ? null
        : {..._clone(record.data), 'id': id};
  }

  static bool _localOnly(String collection) => collection.startsWith('local');
  static final _safeSegment = RegExp(r'^[a-zA-Z0-9_.-]{1,96}$');

  void _checkKey(String collection, String id) {
    if (!_safeSegment.hasMatch(collection) || !_safeSegment.hasMatch(id)) {
      throw const FormatException('This record identifier is not supported.');
    }
  }

  String _newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  int _nextStamp() {
    _stamp = max(DateTime.now().millisecondsSinceEpoch, _stamp + 1);
    return _stamp;
  }

  Future<void> upsert(String collection, LedgerRow row) async {
    // Take ownership of a snapshot before queuing it.
    final input = _clone(row);
    final id = input.remove('id')?.toString() ?? _newId();
    _checkKey(collection, id);
    await _enqueue(() async {
      if (collection == 'transactions' &&
          !input.containsKey('importFingerprint')) {
        final fingerprint =
            _records[(collection, id)]?.data['importFingerprint'];
        if (fingerprint is String) input['importFingerprint'] = fingerprint;
      }
      _validate(collection, id, input);
      await _put(
        _Record(
          collection,
          id,
          _nextStamp(),
          input,
          dirty: cloudEnabled && !_localOnly(collection),
        ),
      );
    });
    if (cloudEnabled) unawaited(sync());
  }

  Future<void> remove(String collection, String id) async {
    _checkKey(collection, id);
    await _enqueue(() async {
      if (collection == 'wallets' &&
          rows('transactions')
              .any((t) => t['walletId'] == id || t['toWalletId'] == id)) {
        throw const FormatException(
          'This wallet has transactions. Move or remove them first.',
        );
      }
      await _put(
        _Record(
          collection,
          id,
          _nextStamp(),
          {},
          removed: true,
          dirty: cloudEnabled && !_localOnly(collection),
        ),
      );
    });
    if (cloudEnabled) unawaited(sync());
  }

  void _validate(String collection, String id, LedgerRow input) {
    if (!const {
      'wallets',
      'transactions',
      'budgets',
      'goals',
      'contributions',
    }.contains(collection))
      return;
    if (collection != 'contributions') {
      final labelField = collection == 'transactions' ? 'title' : 'name';
      final label = (input[labelField] as String?)?.trim() ?? '';
      if (label.isEmpty || label.length > 180)
        throw const FormatException('Enter a name from 1 to 180 characters.');
      input[labelField] = label;
    }
    final rawCurrency = input['currency'];
    if (rawCurrency != null && rawCurrency is! String) {
      throw const FormatException('Choose a valid currency.');
    }
    final currency = (rawCurrency as String? ?? 'INR').trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency))
      throw const FormatException('Choose a valid currency.');
    input['currency'] = currency;
    switch (collection) {
      case 'wallets':
        final opening = input['openingMinor'] ?? 0;
        _requireAmount(opening, signed: true);
        input['openingMinor'] = opening;
        final previous = row(collection, id);
        if (previous != null &&
            previous['currency'] != currency &&
            rows('transactions')
                .any((t) => t['walletId'] == id || t['toWalletId'] == id)) {
          throw const FormatException(
            'Currency cannot change after a wallet has transactions.',
          );
        }
      case 'transactions':
        _requireAmount(input['amountMinor']);
        final kind = input['type'];
        if (!const {'expense', 'income', 'transfer'}.contains(kind))
          throw const FormatException('Choose a transaction type.');
        final wallet = row('wallets', input['walletId']?.toString() ?? '');
        if (wallet == null)
          throw const FormatException('Choose an existing wallet.');
        if (wallet['currency'] != currency)
          throw const FormatException(
            'The transaction currency must match its wallet.',
          );
        if (kind == 'transfer') {
          final destination = row(
            'wallets',
            input['toWalletId']?.toString() ?? '',
          );
          if (destination == null || destination['id'] == wallet['id']) {
            throw const FormatException('Choose a different receiving wallet.');
          }
          if (destination['currency'] != currency) {
            throw const FormatException(
              'Transfers between different currencies are not supported.',
            );
          }
        } else {
          input.remove('toWalletId');
        }
        final date = _dateOf(input['date']);
        if (date == null) {
          throw const FormatException('Enter a valid transaction date.');
        }
        input['date'] = date.toUtc().toIso8601String();
      case 'budgets':
        _requireAmount(input['limitMinor']);
      case 'goals':
        _requireAmount(input['targetMinor']);
        final previous = row(collection, id);
        if (previous != null &&
            previous['currency'] != currency &&
            rows('contributions').any((entry) => entry['goalId'] == id)) {
          throw const FormatException(
            'Currency cannot change after a goal has contributions.',
          );
        }
      case 'contributions':
        _requireAmount(input['amountMinor']);
        final goal = row('goals', input['goalId']?.toString() ?? '');
        if (goal == null)
          throw const FormatException('Choose an existing goal.');
        final givenCurrency = input['currency'];
        if (givenCurrency != goal['currency'])
          throw const FormatException(
            'The contribution currency must match its goal.',
          );
    }
  }

  static void _requireAmount(Object? value, {bool signed = false}) {
    if (value is! int ||
        value < (signed ? -_maxMinor : 1) ||
        value > _maxMinor) {
      throw FormatException(
        signed ? 'Enter a valid opening balance.' : 'Enter a positive amount.',
      );
    }
  }

  Future<void> _put(_Record record) async {
    if (_closed) return;
    final key = (record.collection, record.id);
    await db?.insert('ledger_records', {
      'scope': scope,
      'collection': record.collection,
      'id': record.id,
      'data': jsonEncode(record.data),
      'updated_at': record.updatedAt,
      'removed': record.removed ? 1 : 0,
      'dirty': record.dirty ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (_closed) return;
    _records[key] = record;
    _emit();
  }

  Future<void> merge(Iterable<LedgerRow> records) => _enqueue(() async {
    for (final wire in records) {
      final collection = wire['collection'];
      final id = wire['id'];
      final updatedAt = wire['updatedAt'];
      final data = wire['data'];
      if (collection is! String ||
          id is! String ||
          updatedAt is! int ||
          updatedAt < 1 ||
          data is! Map ||
          _localOnly(collection) ||
          !_safeSegment.hasMatch(collection) ||
          !_safeSegment.hasMatch(id))
        continue;
      final old = _records[(collection, id)];
      // Stable remote echoes must never overwrite a newer locally queued edit.
      if (old != null && old.updatedAt >= updatedAt) continue;
      try {
        final copy = _clone(data);
        // Local-only receipt references survive remotely edited record metadata.
        if (wire['removed'] != true && old != null) {
          for (final field in [
            'receiptPath',
            'localReceiptPath',
            'localPath',
          ]) {
            if (old.data.containsKey(field)) copy[field] = old.data[field];
          }
        }
        // Firestore may deliver a transaction before its wallet; validate these
        // references when editing locally, not while merging account snapshots.
        _stamp = max(_stamp, updatedAt);
        await _put(
          _Record(
            collection,
            id,
            updatedAt,
            copy,
            removed: wire['removed'] == true,
          ),
        );
      } on FormatException {
        // Ignore a malformed remote record rather than making the ledger unusable.
      } on JsonUnsupportedObjectError {
        // Non-JSON Firestore values are not part of the ledger wire schema.
      }
    }
  });

  Future<void> sync() {
    if (_closed || !cloudEnabled) return Future.value();
    _retryTimer?.cancel();
    _retryTimer = null;
    return _syncInFlight ??= _push().whenComplete(() {
      _syncInFlight = null;
      if (!_closed && syncError == null && pendingSync > 0) {
        // Cover an edit committed between the last scan and future completion.
        unawaited(sync());
      }
    });
  }

  Future<void> _push() async {
    await _mutations;
    try {
      while (!_closed) {
        final pending = _records.values.where((r) => r.dirty).toList();
        if (pending.isEmpty) break;
        for (final record in pending) {
          if (_closed) return;
          final key = (record.collection, record.id);
          if (!identical(_records[key], record)) continue;
          await writeCloud!(record.wire());
          await _enqueue(() async {
            if (identical(_records[key], record)) await _put(record.clean());
          });
        }
      }
      syncError = null;
      _retryDelay = 3;
    } catch (_) {
      syncError = 'Sync paused. Changes are saved on this device.';
      if (!_closed && pendingSync > 0) {
        // Retry foreground pending writes even when the network restored
        // without any Firestore document differences to trigger a snapshot.
        _retryTimer?.cancel();
        _retryTimer = Timer(Duration(seconds: _retryDelay), () {
          _retryTimer = null;
          unawaited(sync());
        });
        _retryDelay = min(_retryDelay * 2, 60);
      }
    } finally {
      _emit();
    }
  }

  Map<String, int> _balancesFor(Iterable<_Record> wallets, String currency) {
    final balances = {
      for (final wallet in wallets)
        wallet.id: _int(wallet.data['openingMinor']),
    };
    for (final record in _records.values) {
      if (record.removed || record.collection != 'transactions') continue;
      final t = record.data;
      if (t['currency'] != currency) continue;
      final amount = _int(t['amountMinor']);
      if (amount < 1 || amount > _maxMinor) continue;
      final source = t['walletId'];
      final destination = t['toWalletId'];
      if (source is String && balances.containsKey(source)) {
        if (t['type'] == 'income')
          balances[source] = balances[source]! + amount;
        if (t['type'] == 'expense' || t['type'] == 'transfer') {
          balances[source] = balances[source]! - amount;
        }
      }
      if (t['type'] == 'transfer' &&
          destination is String &&
          balances.containsKey(destination)) {
        balances[destination] = balances[destination]! + amount;
      }
    }
    return balances;
  }

  int walletBalanceMinor(String walletId) {
    final wallet = _records[('wallets', walletId)];
    final currency = wallet?.data['currency'];
    if (wallet == null || wallet.removed || currency is! String) return 0;
    return _balancesFor([wallet], currency)[walletId] ?? 0;
  }

  int balanceMinor(String currency) {
    final code = currency.trim().toUpperCase();
    final wallets = _records.values.where(
      (r) =>
          !r.removed && r.collection == 'wallets' && r.data['currency'] == code,
    );
    return _balancesFor(wallets, code).values.fold(0, (a, b) => a + b);
  }

  ({int incomeMinor, int expenseMinor}) totals(
    String currency, {
    DateTime? from,
    DateTime? until,
  }) {
    var income = 0, expense = 0;
    for (final t in transactionsFor(currency, from: from, until: until)) {
      final amount = _int(t['amountMinor']);
      if (t['type'] == 'income') income += amount;
      if (t['type'] == 'expense') expense += amount;
    }
    return (incomeMinor: income, expenseMinor: expense);
  }

  Map<String, int> categoryExpenses(
    String currency, {
    DateTime? from,
    DateTime? until,
  }) {
    final by = <String, int>{};
    for (final t in transactionsFor(currency, from: from, until: until)) {
      if (t['type'] != 'expense') continue;
      final category =
          t['category'] is String && (t['category'] as String).trim().isNotEmpty
          ? t['category'] as String
          : 'Other';
      by.update(
        category,
        (amount) => amount + _int(t['amountMinor']),
        ifAbsent: () => _int(t['amountMinor']),
      );
    }
    return by;
  }

  /// Date window is half open: [from, until).
  List<LedgerRow> transactionsFor(
    String currency, {
    DateTime? from,
    DateTime? until,
  }) => rows('transactions').where((t) {
    final date = _dateOf(t['date']);
    return t['currency'] == currency.trim().toUpperCase() &&
        _int(t['amountMinor']) > 0 &&
        date != null &&
        (from == null || !date.isBefore(from)) &&
        (until == null || date.isBefore(until));
  }).toList();

  int goalSavedMinor(String goalId) {
    final goal = row('goals', goalId);
    if (goal == null) return 0;
    return rows('contributions')
        .where(
          (c) => c['goalId'] == goalId && c['currency'] == goal['currency'],
        )
        .fold(
          _int(goal['openingMinor']),
          (total, c) => total + _int(c['amountMinor']),
        );
  }

  bool containsImportFingerprint(String fingerprint) =>
      rows('transactions').any((t) => t['importFingerprint'] == fingerprint);

  static int _int(Object? v) => v is int ? v : 0;
  static DateTime? _dateOf(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;
  void _emit() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _retryTimer?.cancel();
    super.dispose();
  }
}
