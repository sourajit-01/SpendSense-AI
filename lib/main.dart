import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'core/ledger.dart';
import 'core/theme.dart';
import 'features/cloud.dart';
import 'features/privacy_gate.dart';
import 'features/shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SpendApp());
}

typedef _Boot = ({Database database, SharedPreferences prefs, bool cloud});

class SpendApp extends StatefulWidget {
  const SpendApp({super.key});
  @override
  State<SpendApp> createState() => _SpendAppState();
}

class _SpendAppState extends State<SpendApp> {
  bool _splashStarted = false;
  late Future<_Boot> _boot = _loadWithSplash();

  Future<void> _holdSplash() async {
    await WidgetsBinding.instance.endOfFrame;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await const MethodChannel('spendsense/splash')
            .invokeMethod<bool>('waitForNativeSplash')
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // Continue if the native callback is unavailable.
      }
    }

    if (mounted) {
      setState(() => _splashStarted = true);
    }

    await Future<void>.delayed(const Duration(milliseconds: 1750));
  }

  Future<_Boot> _loadWithSplash() async {
    final splash = _holdSplash();

    try {
      return await _load();
    } finally {
      await splash;
    }
  }

  Widget _buildSplash() {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: _splashStarted ? 1 : 0),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: 0.65 + (value * 0.35),
          child: Transform.scale(scale: 0.94 + (value * 0.06), child: child),
        );
      },
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SpendMark(size: 90),
            SizedBox(height: 22),
            Text(
              'SpendSense AI',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Manrope',
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'Spend smarter. Save better.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<_Boot> _load() async {
    final db = await Ledger.open();
    final prefs = await SharedPreferences.getInstance();
    final cloud = await SpendCloud.initialize();
    return (database: db, prefs: prefs, cloud: cloud);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _boot,
    builder: (context, snapshot) {
      final config = snapshot.data;
      return MaterialApp(
        title: 'SpendSense AI',
        builder: (context, child) => config == null
            ? (child ?? const SizedBox.shrink())
            : SpendPrivacyGate(
                preferences: config.prefs,
                child: child ?? const SizedBox.shrink(),
              ),
        debugShowCheckedModeBanner: false,
        theme: spendTheme(),
        darkTheme: spendTheme(),
        themeMode: ThemeMode.dark,
        home: config == null
            ? Scaffold(
                body: Center(
                  child: snapshot.hasError
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Could not open your finance workspace.',
                            ),
                            TextButton(
                              onPressed: () => setState(() => _boot = _load()),
                              child: const Text('Retry'),
                            ),
                          ],
                        )
                      : _buildSplash(),
                ),
              )
            : _Entry(config: config),
      );
    },
  );
}

class _Entry extends StatefulWidget {
  const _Entry({required this.config});
  final _Boot config;
  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  String? _lastUid;

  Widget _gate(User? user) {
    final uid = user?.uid;
    if (_lastUid != null && _lastUid != uid) {
      final navigator = Navigator.maybeOf(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lastUid == uid && navigator?.mounted == true) {
          navigator!.popUntil((route) => route.isFirst);
        }
      });
    }
    _lastUid = uid;
    if (user == null) {
      return SignInPage(ready: widget.config.cloud);
    }
    return _OpenLedger(
      key: ValueKey(user.uid),
      config: widget.config,
      user: user,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.config.cloud) return _gate(null);
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      initialData: FirebaseAuth.instance.currentUser,
      builder: (_, s) => _gate(s.data),
    );
  }
}

class _OpenLedger extends StatefulWidget {
  const _OpenLedger({super.key, required this.config, required this.user});
  final _Boot config;
  final User user;
  @override
  State<_OpenLedger> createState() => _OpenLedgerState();
}

class _OpenLedgerState extends State<_OpenLedger> {
  late final Ledger ledger;
  late final Future<void> ready;
  StreamSubscription<List<Map<String, dynamic>>>? subscription;
  String? syncWarning;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    final uid = widget.user.uid;
    ledger = Ledger(
      db: widget.config.database,
      scope: uid,
      writeCloud: (row) => SpendCloud.writeRecord(uid, row),
    );
    ready = _open(uid);
  }

  Future<void> _open(String uid) async {
    await ledger.load();
    if (!mounted) return;
    subscription = SpendCloud.watchRecords(uid).listen(
      (records) async {
        try {
          await ledger.merge(records);
          if (mounted && syncWarning != null)
            setState(() => syncWarning = null);
        } catch (_) {
          if (mounted)
            setState(
              () => syncWarning =
                  'Cloud sync paused. Local records are still available.',
            );
        }
      },
      onError: (Object _) {
        if (mounted)
          setState(
            () => syncWarning =
                'Could not reach cloud sync. Your records stay on this device.',
          );
      },
    );
    unawaited(ledger.sync());
    _retry = Timer.periodic(const Duration(seconds: 45), (_) {
      if (mounted && ledger.pendingSync > 0) unawaited(ledger.sync());
    });
  }

  @override
  void dispose() {
    _retry?.cancel();
    subscription?.cancel();
    ledger.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: ready,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return const Scaffold(
          body: Center(child: Text('Local records could not be opened.')),
        );
      if (snapshot.connectionState != ConnectionState.done)
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      return SpendShell(
        ledger: ledger,
        user: widget.user,
        onSignIn: () {},
        prefs: widget.config.prefs,
        cloudReady: widget.config.cloud,
        syncWarning: syncWarning,
      );
    },
  );
}
