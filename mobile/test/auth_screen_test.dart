import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grinobeats/api.dart';
import 'package:grinobeats/main.dart';

void main() {
  testWidgets(
    'registration validates identity fields before any network request',
    (tester) async {
      final api = Api();
      await tester.pumpWidget(MaterialApp(home: AuthScreen(api: api)));
      final register = find.text('New here? Register');
      await tester.ensureVisible(register);
      await tester.tap(register);
      await tester.pumpAndSettle();
      expect(find.text('Create your account'), findsOneWidget);
      expect(find.text('I want to sell beats'), findsOneWidget);
      final submit = find.widgetWithText(FilledButton, 'Create account');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Enter your name'), findsOneWidget);
      expect(find.text('Enter a valid email'), findsOneWidget);
      expect(find.text('Use at least 10 characters'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    },
  );
}
