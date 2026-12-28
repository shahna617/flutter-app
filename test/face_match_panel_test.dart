import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardly_app/core/auth/auth_service.dart';
import 'package:guardly_app/core/session/session_provider.dart';
import 'package:guardly_app/screens/admin/face_match_panel.dart';
import 'package:guardly_app/services/embeddings_cache_service.dart';
import 'package:guardly_app/services/face_identification_service.dart';
import 'package:provider/provider.dart';

class _FakeAuthService implements AuthService {
  @override
  Future<AuthResult?> loadSavedLogin() async => null;

  @override
  Future<AuthResult> login(String username, String password) async {
    return AuthResult(
      token: 'test-token',
      role: UserRole.admin,
      username: username,
    );
  }

  @override
  Future<String?> getToken() async => null;

  @override
  Future<void> logout() async {}
}

/// Returns a fixed answer, or throws, without using the phone plugins.
class _FakeIdentification implements FaceIdentificationService {
  _FakeIdentification({this.result, this.error});

  final FaceIdentification? result;
  final FaceIdentificationException? error;
  int calls = 0;
  String? lastToken;

  @override
  double get threshold => 1.0;

  @override
  Future<FaceIdentification> identify({
    required String imageUrl,
    required String token,
  }) async {
    calls++;
    lastToken = token;
    if (error != null) throw error!;
    return result!;
  }
}

Future<Widget> _buildPanel(_FakeIdentification fake, {bool loggedIn = true}) async {
  final session = SessionProvider(authService: _FakeAuthService());
  if (loggedIn) await session.login('admin1', 'secret');
  return ChangeNotifierProvider<SessionProvider>.value(
    value: session,
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FaceMatchPanel(
            imageUrl: 'https://example.com/photo.jpg',
            service: fake,
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows nothing is checked until the button is tapped', (tester) async {
    final fake = _FakeIdentification(
      result: const FaceIdentification(status: IdentificationStatus.noFace),
    );
    await tester.pumpWidget(await _buildPanel(fake));

    expect(find.text('Face match'), findsOneWidget);
    expect(find.text('Identify person'), findsOneWidget);
    expect(fake.calls, 0);
  });

  testWidgets('matched result shows name, department, register number, confidence',
      (tester) async {
    final fake = _FakeIdentification(
      result: FaceIdentification(
        status: IdentificationStatus.matched,
        student: StudentEmbedding(
          id: 1,
          name: 'Asha Menon',
          registerNumber: 'R123',
          department: 'Computer Science',
          embedding: List<double>.filled(192, 0.1),
        ),
        distance: 0.6,
        confidence: 0.7,
      ),
    );
    await tester.pumpWidget(await _buildPanel(fake));

    await tester.tap(find.text('Identify person'));
    await tester.pumpAndSettle();

    expect(fake.calls, 1);
    expect(fake.lastToken, 'test-token');
    expect(find.text('Asha Menon'), findsOneWidget);
    expect(find.text('Computer Science'), findsOneWidget);
    expect(find.text('R123'), findsOneWidget);
    expect(find.text('70%'), findsOneWidget);
  });

  testWidgets('no match, no face and no registered faces show clear messages',
      (tester) async {
    final cases = {
      IdentificationStatus.noMatch: 'No registered student matches this face.',
      IdentificationStatus.noFace: 'No face was found in this photo.',
      IdentificationStatus.noRegisteredFaces:
          'No student faces are registered yet.',
    };
    for (final entry in cases.entries) {
      final fake = _FakeIdentification(
        result: FaceIdentification(status: entry.key),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(await _buildPanel(fake));
      await tester.tap(find.text('Identify person'));
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
    }
  });

  testWidgets('shows the error message and a Try again button', (tester) async {
    final fake = _FakeIdentification(
      error: const FaceIdentificationException('Could not download the photo.'),
    );
    await tester.pumpWidget(await _buildPanel(fake));

    await tester.tap(find.text('Identify person'));
    await tester.pumpAndSettle();

    expect(find.text('Could not download the photo.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('without a login token it asks the admin to log in again',
      (tester) async {
    final fake = _FakeIdentification(
      result: const FaceIdentification(status: IdentificationStatus.noFace),
    );
    await tester.pumpWidget(await _buildPanel(fake, loggedIn: false));

    await tester.tap(find.text('Identify person'));
    await tester.pumpAndSettle();

    expect(find.text('Your session has expired. Please log in again.'), findsOneWidget);
    expect(fake.calls, 0);
  });
}