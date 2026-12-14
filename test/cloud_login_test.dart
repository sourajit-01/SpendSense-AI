import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendsense/features/cloud.dart';

void main() {
  testWidgets('unconfigured app explains setup and has no guest entry', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SignInPage(ready: false)));
    final button = find.widgetWithText(FilledButton, 'Sign in');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(find.text('Continue on this device'), findsNothing);
    expect(find.textContaining('Firebase is not connected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'cloud-ready forms open and validate before making network requests',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SignInPage(ready: true)));
      expect(find.text('Continue on this device'), findsNothing);
      final signup = find.widgetWithText(TextButton, 'Create an account');
      await tester.ensureVisible(signup);
      await tester.tap(signup);
      await tester.pumpAndSettle();
      expect(find.text('Full name'), findsOneWidget);
      final create = find.widgetWithText(FilledButton, 'Create account');
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid email.'), findsOneWidget);
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
      final back = find.widgetWithText(TextButton, 'Back to sign in');
      await tester.ensureVisible(back);
      await tester.tap(back);
      await tester.pumpAndSettle();
      final forgot = find.widgetWithText(TextButton, 'Forgot password?');
      await tester.ensureVisible(forgot);
      await tester.tap(forgot);
      await tester.pumpAndSettle();
      expect(find.text('Send reset link'), findsOneWidget);
      expect(find.text('Password'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
