import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/auth/auth_service.dart';
import 'package:itilms_mobile/screens/login_code_screen.dart';

void main() {
  testWidgets('the code screen fits a small phone and enables the button at six digits', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var back = false;
    await tester.pumpWidget(MaterialApp(
      home: LoginCodeScreen(owed: const LoginChallenge('c', 'ro***@gmail.com'), onBack: () => back = true),
    ));
    await tester.pump();

    bool enabled() => tester.widget<FilledButton>(find.byType(FilledButton)).onPressed != null;
    await tester.enterText(find.byType(TextField), '48 21a');
    await tester.pump();
    expect(enabled(), isFalse);
    await tester.enterText(find.byType(TextField), '4829137');
    await tester.pump();
    expect(enabled(), isTrue);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('7'), findsNothing);

    await tester.ensureVisible(find.text('Sign in again to get a new code'));
    await tester.tap(find.text('Sign in again to get a new code'));
    expect(back, isTrue);
    expect(tester.takeException(), isNull);
  });
}
