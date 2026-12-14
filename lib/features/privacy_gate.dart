import 'package:material_ui/material_ui.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme.dart';

/// Covers the entire Navigator, including pushed screens and dialogs.
class SpendPrivacyGate extends StatefulWidget {
  const SpendPrivacyGate({
    super.key,
    required this.preferences,
    required this.child,
  });
  final SharedPreferences preferences;
  final Widget child;
  static SpendPrivacyGateState? of(BuildContext context) =>
      context.findAncestorStateOfType<SpendPrivacyGateState>();
  @override
  SpendPrivacyGateState createState() => SpendPrivacyGateState();
}

class SpendPrivacyGateState extends State<SpendPrivacyGate>
    with WidgetsBindingObserver {
  late bool enabled = widget.preferences.getBool('biometric_lock') ?? false;
  late bool locked = enabled;
  bool _busy = false;
  String? _error;
  final _auth = LocalAuthentication();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden) &&
        enabled &&
        !_busy &&
        mounted) {
      setState(() => locked = true);
    }
  }

  Future<bool> setEnabled(bool value) async {
    if (_busy) return enabled;
    _busy = true;
    try {
      if (value &&
          (!await _auth.isDeviceSupported() ||
              !await _auth.authenticate(
                localizedReason: 'Confirm your device screen lock',
                biometricOnly: false,
              )))
        return enabled;
      await widget.preferences.setBool('biometric_lock', value);
      if (mounted) setState(() => enabled = value);
      return value;
    } finally {
      _busy = false;
    }
  }

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await _auth.authenticate(
        localizedReason: 'Unlock SpendSense',
        biometricOnly: false,
      );
      if (ok && mounted) setState(() => locked = false);
    } catch (_) {
      if (mounted)
        setState(
          () => _error = 'Could not unlock. Check your device screen lock.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Offstage(
        offstage: locked,
        child: ExcludeFocus(excluding: locked, child: widget.child),
      ),
      if (locked)
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SpendMark(size: 68),
                const SizedBox(height: 15),
                Text(
                  'SpendSense is locked',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error!),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _unlock,
                  icon: const Icon(Icons.lock_open),
                  label: const Text('Unlock'),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
