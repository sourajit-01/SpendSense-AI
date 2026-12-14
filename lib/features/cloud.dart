import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import 'education_ai.dart';

abstract final class SpendCloud {
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const _bucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');

  static Future<bool> initialize() async {
    if (Firebase.apps.isNotEmpty) return true;
    final hasOverrides = [
      _projectId,
      _appId,
      _apiKey,
      _sender,
    ].every((value) => value.isNotEmpty);
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    if (!hasOverrides && !isAndroid) return false;
    try {
      await Firebase.initializeApp(
        options: hasOverrides
            ? const FirebaseOptions(
                apiKey: _apiKey,
                appId: _appId,
                messagingSenderId: _sender,
                projectId: _projectId,
                storageBucket: _bucket == '' ? null : _bucket,
              )
            : null,
      ).timeout(const Duration(seconds: 12));
      return true;
    } on Exception {
      return false;
    }
  }

  static CollectionReference<Map<String, dynamic>> _records(String uid) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('records');

  static Stream<List<Map<String, dynamic>>> watchRecords(String uid) =>
      _records(uid).snapshots().map(
        (result) => result.docs.map((d) => {...d.data(), 'key': d.id}).toList(),
      );

  static Future<void> writeRecord(
    String uid,
    Map<String, dynamic> record,
  ) async {
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Sign in again to sync.');
    }
    final key = record['key'];
    final updatedAt = record['updatedAt'];
    if (key is! String ||
        key.isEmpty ||
        key.contains('/') ||
        updatedAt is! int) {
      throw ArgumentError('Invalid cloud record.');
    }
    final store = FirebaseFirestore.instance;
    final path = _records(uid).doc(key);
    final data = Map<String, dynamic>.from(record['data'] as Map);
    data.remove(
      'receiptPath',
    ); // Local device paths are not needed in Firestore.
    await store
        .runTransaction((tx) async {
          final original = (await tx.get(path)).data()?['updatedAt'];
          if (original is! int || updatedAt > original) {
            tx.set(path, {
              'key': key,
              'collection': record['collection'],
              'id': record['id'],
              'data': data,
              'updatedAt': updatedAt,
              'removed': record['removed'] == true,
            });
          }
        })
        .timeout(const Duration(seconds: 12));
  }

  static HttpsCallable _call(String name, {int seconds = 40}) =>
      FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(
        name,
        options: HttpsCallableOptions(timeout: Duration(seconds: seconds)),
      );

  static Future<String> insights(SpendEducationTopic topic) async {
    final user = Firebase.apps.isEmpty
        ? null
        : FirebaseAuth.instance.currentUser;
    if (user == null) throw const SpendCloudError('Sign in to use AI.');
    if (!user.emailVerified) {
      throw const SpendCloudError(
        'Verify your email, then refresh your account.',
      );
    }
    try {
      SpendEducationAI.endpoint(SpendEducationAI.origin);
      final token = await user.getIdToken().timeout(
        const Duration(seconds: 12),
      );
      if (token == null ||
          token.isEmpty ||
          FirebaseAuth.instance.currentUser?.uid != user.uid) {
        throw const SpendCloudError('Sign in again to use AI.');
      }
      final answer = await SpendEducationAI.request(
        topic,
        firebaseIdToken: token,
      );
      if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
        throw const SpendCloudError('Your account changed. Sign in again.');
      }
      return answer;
    } on SpendEducationAiException catch (e) {
      throw SpendCloudError(e.message);
    } on TimeoutException {
      throw const SpendCloudError('The assistant timed out. Try again.');
    } on FirebaseAuthException {
      throw const SpendCloudError(
        'Could not verify your sign-in. Sign in again.',
      );
    }
  }

  static Future<bool> refreshVerification() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    await user.reload();
    final fresh = FirebaseAuth.instance.currentUser;
    if (fresh?.emailVerified != true) return false;
    await fresh!.getIdToken(true);
    return true;
  }

  static Future<void> deleteAccount(String password) async {
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email;
    if (user == null || email == null) {
      throw const SpendCloudError('Sign in before deleting your account.');
    }
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: email, password: password),
    );
    await user.getIdToken(true);
    try {
      await _call('deleteSpendAccount', seconds: 110).call<void>();
    } on FirebaseFunctionsException catch (e) {
      throw SpendCloudError(
        e.code == 'not-found'
            ? 'Account deletion is not deployed in this Firebase project.'
            : 'Account deletion did not finish. Sign in and retry.',
      );
    }
    await FirebaseAuth.instance.signOut();
  }
}

class SpendCloudError implements Exception {
  const SpendCloudError(this.message);
  final String message;
  @override
  String toString() => message;
}

enum _AuthMode { login, register, reset }

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, required this.ready});
  final bool ready;
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _key = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  _AuthMode _mode = _AuthMode.login;
  bool _busy = false;
  bool _visible = false;
  String? _notice;
  bool get _register => _mode == _AuthMode.register;
  bool get _reset => _mode == _AuthMode.reset;

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  void _switch(_AuthMode mode) {
    _password.clear();
    setState(() {
      _mode = mode;
      _notice = null;
      _visible = false;
    });
  }

  Future<void> _submit() async {
    if (!widget.ready || _busy || !_key.currentState!.validate()) return;
    final mode = _mode;
    setState(() {
      _busy = true;
      _notice = null;
    });
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final name = _name.text.trim();
    final password = _password.text;
    try {
      final auth = FirebaseAuth.instance;
      switch (mode) {
        case _AuthMode.reset:
          await auth.sendPasswordResetEmail(email: email);
          if (mounted)
            setState(
              () => _notice =
                  'If that email has an account, a reset link has been sent.',
            );
        case _AuthMode.register:
          final cred = await auth.createUserWithEmailAndPassword(
            email: email,
            password: password,
          );
          try {
            await cred.user?.updateDisplayName(name);
            await cred.user?.sendEmailVerification();
          } on FirebaseAuthException {
            // Account was created; Profile provides a retry for verification.
          }
          TextInput.finishAutofillContext();
        case _AuthMode.login:
          await auth.signInWithEmailAndPassword(
            email: email,
            password: password,
          );
          TextInput.finishAutofillContext();
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      final notice = switch (e.code) {
        'invalid-credential' || 'wrong-password' || 'user-not-found' =>
          mode == _AuthMode.reset
              ? 'If that email has an account, a reset link has been sent.'
              : 'The email or password did not match.',
        'email-already-in-use' => 'An account may already exist. Try signing in or resetting the password.',
        'invalid-email' => 'Enter a valid email address.',
        'weak-password' => 'Choose a stronger password.',
        'operation-not-allowed' =>
          'Email/password sign-in is not enabled in this Firebase project.',
        'network-request-failed' =>
          'No connection. Try again when you’re online.',
        'too-many-requests' =>
          'Too many attempts. Wait a little and try again.',
        _ => 'Could not complete that request. Try again.',
      };
      setState(() => _notice = notice);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = _register
        ? 'Start tracking'
        : _reset
        ? 'Reset your password'
        : 'Welcome back';
    final enabled = widget.ready && !_busy;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SpendPanel(
                    padding: const EdgeInsets.all(22),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SpendMark(size: 40),
                        SizedBox(height: 12),
                        Text(
                          'SpendSense AI',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 29,
                            fontFamily: 'Manrope',
                            letterSpacing: -0.9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Track smarter. Spend better. Save more.',
                          style: TextStyle(color: Color(0xffdcbda8)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _reset
                        ? 'Get an email link to choose a new password.'
                        : _register
                        ? 'Create a private cloud workspace.'
                        : 'Sign in to sync your wallets and spending.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  if (!widget.ready)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 13),
                      child: Text(
                        'Firebase is not connected in this build. Add the Android client configuration to enable sign-in.',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ),
                  AutofillGroup(
                    child: Form(
                      key: _key,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_register) ...[
                            TextFormField(
                              enabled: enabled,
                              controller: _name,
                              autofillHints: const [AutofillHints.name],
                              textCapitalization: TextCapitalization.words,
                              maxLength: 80,
                              decoration: const InputDecoration(
                                labelText: 'Full name',
                                prefixIcon: Icon(Icons.person_outline),
                                counterText: '',
                              ),
                              validator: (s) => (s?.trim().length ?? 0) < 2
                                  ? 'Enter your name.'
                                  : null,
                            ),
                            const SizedBox(height: 10),
                          ],
                          TextFormField(
                            enabled: enabled,
                            controller: _email,
                            autofillHints: const [AutofillHints.email],
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: 'Email address',
                              prefixIcon: Icon(Icons.mail_outline),
                            ),
                            validator: (s) =>
                                RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                    .hasMatch((s ?? '').trim())
                                ? null
                                : 'Enter a valid email.',
                          ),
                          if (!_reset) ...[
                            const SizedBox(height: 10),
                            TextFormField(
                              enabled: enabled,
                              controller: _password,
                              obscureText: !_visible,
                              enableSuggestions: false,
                              autocorrect: false,
                              autofillHints: [
                                _register
                                    ? AutofillHints.newPassword
                                    : AutofillHints.password,
                              ],
                              onFieldSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  onPressed: !enabled
                                      ? null
                                      : () => setState(
                                          () => _visible = !_visible,
                                        ),
                                  tooltip: _visible
                                      ? 'Hide password'
                                      : 'Show password',
                                  icon: Icon(
                                    _visible
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                ),
                              ),
                              validator: (s) =>
                                  (s?.length ?? 0) < (_register ? 8 : 1)
                                  ? (_register
                                        ? 'Use at least 8 characters.'
                                        : 'Enter your password.')
                                  : null,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (_mode == _AuthMode.login)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _busy
                            ? null
                            : () => _switch(_AuthMode.reset),
                        child: const Text('Forgot password?'),
                      ),
                    )
                  else
                    const SizedBox(height: 12),
                  if (_notice case final notice?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Semantics(liveRegion: true, child: Text(notice)),
                    ),
                  FilledButton.icon(
                    onPressed: enabled ? _submit : null,
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 17,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.arrow_forward_rounded),
                    label: Text(
                      _register
                          ? 'Create account'
                          : _reset
                          ? 'Send reset link'
                          : 'Sign in',
                    ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _switch(
                            _mode == _AuthMode.login
                                ? _AuthMode.register
                                : _AuthMode.login,
                          ),
                    child: Text(
                      _mode == _AuthMode.login
                          ? 'Create an account'
                          : 'Back to sign in',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
