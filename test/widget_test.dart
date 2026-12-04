import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:guardly_app/app/role_gate.dart';
import 'package:guardly_app/core/auth/auth_service.dart';
import 'package:guardly_app/core/session/session_provider.dart';
import 'package:guardly_app/screens/login_screen.dart';

/// Fake service: no saved login, and no real storage or network.
class FakeAuthService extends AuthService {
  @override
  Future<AuthResult?> loadSavedLogin() async => null;

  @override
  Future<void> logout() async {}
}

void main() {
  testWidgets('RoleGate shows the login screen when there is no saved login',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) =>
                SessionProvider(authService: FakeAuthService())..restore(),
          ),
        ],
        child: const MaterialApp(home: RoleGate()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}