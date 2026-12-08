import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardly_app/core/auth/auth_service.dart';
import 'package:guardly_app/core/session/session_provider.dart';
import 'package:guardly_app/core/widgets/outline_danger_button.dart';
import 'package:guardly_app/core/widgets/report_card.dart';
import 'package:guardly_app/screens/admin/report_detail_screen.dart';
import 'package:guardly_app/screens/admin/report_list_screen.dart';
import 'package:guardly_app/services/incident_service.dart'
    show IncidentException;
import 'package:guardly_app/services/reports_service.dart';
import 'package:provider/provider.dart';

/// Auth fake that never touches secure storage or the network.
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

/// Reports fake with scripted list responses and an optional submit error.
class _FakeReportsService extends ReportsService {
  _FakeReportsService(this._responses);

  final List<List<AdminIncident>> _responses;

  int fetchCount = 0;
  int submitCount = 0;
  Object? submitError;

  @override
  Future<List<AdminIncident>> fetchAdminIncidents({required String token}) async {
    final index =
        fetchCount < _responses.length ? fetchCount : _responses.length - 1;
    fetchCount++;
    return _responses[index];
  }

  @override
  Future<ReviewResult> submitReview({
    required String token,
    required int incidentId,
    required String action,
    String? reason,
  }) async {
    submitCount++;
    final error = submitError;
    if (error != null) {
      throw error;
    }
    return ReviewResult(
      incidentId: incidentId,
      status: 'Pending Rejection',
      rejectionCount: 1,
      message: 'Report rejected',
    );
  }
}

AdminIncident _incident({
  int id = 1,
  String status = 'Pending',
  String? firstRejectedByUsername,
}) {
  return AdminIncident(
    id: id,
    category: 'Safety Hazard',
    locationText: 'Block A',
    status: status,
    firstRejectedByUsername: firstRejectedByUsername,
    reporterUsername: 'student1',
    createdAt: DateTime(2026, 11, 14),
  );
}

Future<SessionProvider> _loggedInSession(String username) async {
  final session = SessionProvider(authService: _FakeAuthService());
  await session.login(username, 'secret');
  return session;
}

Widget _wrap(SessionProvider session, Widget child) {
  return ChangeNotifierProvider<SessionProvider>.value(
    value: session,
    child: MaterialApp(home: child),
  );
}

void main() {
  testWidgets('report list reloads after the detail screen closes',
      (tester) async {
    final service = _FakeReportsService([
      [_incident(status: 'Pending')],
      [_incident(status: 'Resolved')],
    ]);
    final session = await _loggedInSession('admin1');

    await tester.pumpWidget(
      _wrap(
        session,
        Scaffold(
          body: SingleChildScrollView(
            child: ReportListScreen(reportsService: service),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(service.fetchCount, 1);
    expect(find.byType(ReportCard), findsOneWidget);

    await tester.tap(find.byType(ReportCard));
    await tester.pumpAndSettle();
    expect(find.text('Report details'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('Report details'), findsNothing);
    expect(service.fetchCount, 2);
  });

  testWidgets('report list shows the middle-dot rejection counter',
      (tester) async {
    final service = _FakeReportsService([
      [_incident(status: 'Pending Rejection', firstRejectedByUsername: 'admin1')],
    ]);
    final session = await _loggedInSession('admin1');

    await tester.pumpWidget(
      _wrap(
        session,
        Scaffold(
          body: SingleChildScrollView(
            child: ReportListScreen(reportsService: service),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Rejection needs two admins · 1 of 2 so far'),
      findsOneWidget,
    );
  });

  testWidgets('reject sheet keeps the reason and stays open after a failure',
      (tester) async {
    final incident = _incident();
    final service = _FakeReportsService([
      [incident],
    ])..submitError = const IncidentException('Server error (500).');
    final session = await _loggedInSession('admin1');

    await tester.pumpWidget(
      _wrap(
        session,
        ReportDetailScreen(incident: incident, reportsService: service),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(OutlineDangerButton, 'Reject'));
    await tester.pumpAndSettle();
    expect(find.text('Reject report'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Duplicate report');
    await tester.pump();

    await tester.tap(
      find.widgetWithText(OutlineDangerButton, 'Reject').last,
    );
    await tester.pumpAndSettle();

    expect(find.text('Reject report'), findsOneWidget);
    expect(find.text('Server error (500).'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'Duplicate report',
    );

    final rejectButton = tester.widget<OutlineDangerButton>(
      find.widgetWithText(OutlineDangerButton, 'Reject').last,
    );
    expect(rejectButton.loading, isFalse);
    expect(rejectButton.onPressed, isNotNull);

    await tester.tap(
      find.widgetWithText(OutlineDangerButton, 'Reject').last,
    );
    await tester.pumpAndSettle();
    expect(service.submitCount, 2);
  });

  testWidgets('reject is disabled for the admin who already rejected',
      (tester) async {
    final incident = _incident(
      status: 'Pending Rejection',
      firstRejectedByUsername: 'ADMINONE',
    );
    final session = await _loggedInSession(' AdminOne ');
    final service = _FakeReportsService([
      [incident],
    ]);

    await tester.pumpWidget(
      _wrap(
        session,
        ReportDetailScreen(incident: incident, reportsService: service),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'You already rejected this report. A different admin must finish it.',
      ),
      findsOneWidget,
    );
    expect(find.text('Waiting for a second admin to reject.'), findsNothing);
    expect(
      find.text('Rejection needs two admins · 1 of 2 so far'),
      findsOneWidget,
    );

    final rejectButton = tester.widget<OutlineDangerButton>(
      find.widgetWithText(OutlineDangerButton, 'Reject'),
    );
    expect(rejectButton.onPressed, isNull);
  });
}
