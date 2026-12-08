import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardly_app/app/role_gate.dart';
import 'package:guardly_app/core/auth/auth_service.dart';
import 'package:guardly_app/core/session/session_provider.dart';
import 'package:provider/provider.dart';

/// Fake AuthService: no phone storage and no network, so the test is fast and
/// RoleGate's "checking saved login" spinner finishes immediately.
///
/// Usernames decide the role: "student1" -> student, "admin1" -> admin.
/// Password "wrong" simulates a bad login.
class FakeAuthService implements AuthService {
  @override
  Future<AuthResult?> loadSavedLogin() async => null;

  @override
  Future<AuthResult> login(String username, String password) async {
    if (password == 'wrong') {
      throw const AuthException('Invalid username or password.');
    }
    final role = username == 'admin1' ? UserRole.admin : UserRole.student;
    return AuthResult(token: 'fake-token', role: role, username: username);
  }

  @override
  Future<String?> getToken() async => null;

  @override
  Future<void> logout() async {}
}

Widget _buildApp() {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(
        create: (_) => SessionProvider(authService: FakeAuthService())..restore(),
      ),
    ],
    child: const MaterialApp(home: RoleGate()),
  );
}

/// pumpAndSettle can wait forever when a spinner is animating (for example the
/// admin list while it loads), so pump a few fixed frames instead.
Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _logIn(WidgetTester tester, String username, String password) async {
  await tester.enterText(find.byType(TextField).at(0), username);
  await tester.enterText(find.byType(TextField).at(1), password);
  await tester.ensureVisible(find.text('Log in'));
  await tester.tap(find.text('Log in'));
  await _pumpFrames(tester);
}

void main() {
  testWidgets('shows the login screen when there is no saved login', (tester) async {
    await tester.pumpWidget(_buildApp());
    await _pumpFrames(tester);

    expect(find.text('Log in to continue'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
  });

  testWidgets('wrong password shows an error and stays on login', (tester) async {
    await tester.pumpWidget(_buildApp());
    await _pumpFrames(tester);

    await _logIn(tester, 'student1', 'wrong');

    expect(find.text('Invalid username or password.'), findsOneWidget);
    expect(find.text('Log in to continue'), findsOneWidget);
  });

  testWidgets('student logs in, sees StudentShell, and can log out', (tester) async {
    await tester.pumpWidget(_buildApp());
    await _pumpFrames(tester);

    await _logIn(tester, 'student1', 'secret');

    expect(find.text('Student'), findsOneWidget);
    expect(find.text('My reports'), findsOneWidget);
    expect(
      find.text(
        'Student home tab placeholder. Real screen content will be placed here by team members.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Log out (Temporary)').first);
    await _pumpFrames(tester);

    expect(find.text('Log in to continue'), findsOneWidget);
  });

  testWidgets('admin logs in, sees AdminShell, and the Queue tab shows the report queue',
      (tester) async {
    await tester.pumpWidget(_buildApp());
    await _pumpFrames(tester);

    await _logIn(tester, 'admin1', 'secret');

    expect(find.text('Admin'), findsOneWidget);
    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('Alerts'), findsOneWidget);
    expect(
      find.text(
        'Admin overview tab placeholder. Real screen content will be placed here by team members.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Queue'));
    await _pumpFrames(tester);

    // Task 39 screen. In tests the network always answers 400, so the list
    // shows an error card, but the title and filter chips are still there.
    expect(find.text('Report queue'), findsOneWidget);
    expect(find.text('Pending Rejection'), findsOneWidget);
  });
}
