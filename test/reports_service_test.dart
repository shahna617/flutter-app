import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guardly_app/services/incident_service.dart' show IncidentException;
import 'package:guardly_app/services/reports_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('ReportsService.fetchAdminIncidents', () {
    test('parses a plain JSON list response and sends Token header', () async {
      String? capturedAuth;
      String? capturedPath;

      final client = MockClient((request) async {
        capturedAuth = request.headers['Authorization'];
        capturedPath = request.url.path;
        return http.Response(
          jsonEncode([
            {
              'id': 42,
              'category': 'Safety Hazard',
              'description': 'Broken handrail near stairwell',
              'location_text': 'Block B',
              'image_url': 'https://example.com/photo.jpg',
              'is_anonymous': false,
              'status': 'Pending',
              'rejection_reason': null,
              'first_rejected_by': null,
              'first_rejected_by_username': null,
              'second_rejected_by': null,
              'second_rejected_by_username': null,
              'created_at': '2026-11-14T10:00:00Z',
              'updated_at': '2026-11-14T10:05:00Z',
              'reported_by': 7,
              'reporter_username': 'student_alice',
            },
          ]),
          200,
        );
      });

      final service = ReportsService(client: client);
      final results = await service.fetchAdminIncidents(token: 'admin-token-123');

      expect(capturedAuth, 'Token admin-token-123');
      expect(capturedPath, '/api/incidents/admin/');
      expect(results, hasLength(1));

      final item = results.first;
      expect(item.id, 42);
      expect(item.category, 'Safety Hazard');
      expect(item.description, 'Broken handrail near stairwell');
      expect(item.locationText, 'Block B');
      expect(item.imageUrl, 'https://example.com/photo.jpg');
      expect(item.isAnonymous, false);
      expect(item.status, 'Pending');
      expect(item.rejectionReason, isNull);
      expect(item.reportedBy, 7);
      expect(item.reporterUsername, 'student_alice');
      expect(item.createdAt, DateTime.utc(2026, 11, 14, 10, 0, 0));
      expect(item.updatedAt, DateTime.utc(2026, 11, 14, 10, 5, 0));
    });

    test('parses a paginated {"results": []} response', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'count': 1,
            'results': [
              {
                'id': 11,
                'category': 'Vandalism',
                'description': 'Wall graffiti',
                'location_text': 'Library',
                'is_anonymous': true,
                'status': 'Under Review',
                'created_at': '2026-11-15T08:30:00Z',
                'reported_by': null,
                'reporter_username': 'Anonymous Student',
              },
            ],
          }),
          200,
        );
      });

      final service = ReportsService(client: client);
      final results = await service.fetchAdminIncidents(token: 'tok');

      expect(results, hasLength(1));
      expect(results.first.id, 11);
      expect(results.first.status, 'Under Review');
      expect(results.first.reporterUsername, 'Anonymous Student');
      expect(results.first.reportedBy, isNull);
    });

    test('sorts incidents newest first by created_at', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode([
            {
              'id': 1,
              'status': 'Pending',
              'created_at': '2026-11-10T08:00:00Z',
            },
            {
              'id': 3,
              'status': 'Pending',
              'created_at': '2026-11-12T12:00:00Z',
            },
            {
              'id': 2,
              'status': 'Resolved',
              'created_at': '2026-11-11T09:00:00Z',
            },
            {
              'id': 4,
              'status': 'Rejected',
              'created_at': null,
            },
          ]),
          200,
        );
      });

      final service = ReportsService(client: client);
      final results = await service.fetchAdminIncidents(token: 'tok');

      expect(results.map((r) => r.id).toList(), [3, 2, 1, 4]);
    });

    test('tolerates null fields when only id and status are provided', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode([
            {
              'id': 99,
              'category': null,
              'description': null,
              'location_text': null,
              'image_url': null,
              'is_anonymous': null,
              'status': 'Pending Rejection',
              'rejection_reason': null,
              'first_rejected_by': null,
              'first_rejected_by_username': null,
              'second_rejected_by': null,
              'second_rejected_by_username': null,
              'created_at': null,
              'updated_at': null,
              'reported_by': null,
              'reporter_username': null,
            },
          ]),
          200,
        );
      });

      final service = ReportsService(client: client);
      final results = await service.fetchAdminIncidents(token: 'tok');

      expect(results, hasLength(1));
      final item = results.first;
      expect(item.id, 99);
      expect(item.status, 'Pending Rejection');
      expect(item.category, isNull);
      expect(item.description, isNull);
      expect(item.locationText, isNull);
      expect(item.imageUrl, isNull);
      expect(item.isAnonymous, isNull);
      expect(item.rejectionReason, isNull);
      expect(item.firstRejectedBy, isNull);
      expect(item.firstRejectedByUsername, isNull);
      expect(item.secondRejectedBy, isNull);
      expect(item.secondRejectedByUsername, isNull);
      expect(item.createdAt, isNull);
      expect(item.updatedAt, isNull);
      expect(item.reportedBy, isNull);
      expect(item.reporterUsername, isNull);
    });

    test('maps 401 to session expired friendly message', () async {
      final client = MockClient((request) async => http.Response('Unauthorized', 401));
      final service = ReportsService(client: client);

      await expectLater(
        service.fetchAdminIncidents(token: 'expired'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'Your session has expired. Please log in again.',
          ),
        ),
      );
    });

    test('maps 403 to no-access friendly message', () async {
      final client = MockClient((request) async => http.Response('Forbidden', 403));
      final service = ReportsService(client: client);

      await expectLater(
        service.fetchAdminIncidents(token: 'forbidden'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            "You don't have access to this screen.",
          ),
        ),
      );
    });

    test('maps timeout to friendly message without leaking raw exception', () async {
      final client = MockClient((request) async {
        throw TimeoutException('Future not completed');
      });
      final service = ReportsService(client: client);

      await expectLater(
        service.fetchAdminIncidents(token: 'tok'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'The server took too long to respond.',
          ),
        ),
      );
    });

    test('maps network failure to friendly message without leaking raw exception', () async {
      final client = MockClient((request) async {
        throw const SocketException('Failed host lookup: 10.0.2.2');
      });
      final service = ReportsService(client: client);

      await expectLater(
        service.fetchAdminIncidents(token: 'tok'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'Cannot reach the server. Check your internet.',
          ),
        ),
      );
    });

    test('maps 500 to Server error (500).', () async {
      final client = MockClient((request) async => http.Response('Internal Server Error', 500));
      final service = ReportsService(client: client);

      await expectLater(
        service.fetchAdminIncidents(token: 'tok'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'Server error (500).',
          ),
        ),
      );
    });
  });

  group('ReportsService.submitReview', () {
    test('sends POST for approve without reason and parses 200 response', () async {
      String? capturedMethod;
      String? capturedPath;
      String? capturedAuth;
      Map<String, dynamic>? capturedBody;

      final client = MockClient((request) async {
        capturedMethod = request.method;
        capturedPath = request.url.path;
        capturedAuth = request.headers['Authorization'];
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'incident_id': 42,
            'status': 'Resolved',
            'rejection_count': 0,
            'message': 'Incident report approved and resolved.',
          }),
          200,
        );
      });

      final service = ReportsService(client: client);
      final result = await service.submitReview(
        token: 'admin-tok',
        incidentId: 42,
        action: 'approve',
      );

      expect(capturedMethod, 'POST');
      expect(capturedPath, '/api/reviews/incidents/42/review/');
      expect(capturedAuth, 'Token admin-tok');
      expect(capturedBody, {'action': 'approve'});
      expect(capturedBody!.containsKey('reason'), isFalse);

      expect(result.incidentId, 42);
      expect(result.status, 'Resolved');
      expect(result.rejectionCount, 0);
      expect(result.message, 'Incident report approved and resolved.');
    });

    test('sends POST for request_more_info without reason and parses 200 response', () async {
      String? capturedMethod;
      String? capturedPath;
      String? capturedAuth;
      Map<String, dynamic>? capturedBody;

      final client = MockClient((request) async {
        capturedMethod = request.method;
        capturedPath = request.url.path;
        capturedAuth = request.headers['Authorization'];
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'incident_id': 15,
            'status': 'Under Review',
            'rejection_count': 0,
            'message': 'Incident report marked as under review requesting more info.',
          }),
          200,
        );
      });

      final service = ReportsService(client: client);
      final result = await service.submitReview(
        token: 'admin-tok',
        incidentId: 15,
        action: 'request_more_info',
      );

      expect(capturedMethod, 'POST');
      expect(capturedPath, '/api/reviews/incidents/15/review/');
      expect(capturedAuth, 'Token admin-tok');
      expect(capturedBody, {'action': 'request_more_info'});
      expect(capturedBody!.containsKey('reason'), isFalse);

      expect(result.incidentId, 15);
      expect(result.status, 'Under Review');
      expect(result.rejectionCount, 0);
    });

    test('sends POST for reject with trimmed reason and parses 200 response', () async {
      String? capturedMethod;
      String? capturedPath;
      String? capturedAuth;
      Map<String, dynamic>? capturedBody;

      final client = MockClient((request) async {
        capturedMethod = request.method;
        capturedPath = request.url.path;
        capturedAuth = request.headers['Authorization'];
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'incident_id': 7,
            'status': 'Pending Rejection',
            'rejection_count': 1,
            'message': 'Rejection needs two admins - 1 of 2 so far.',
          }),
          200,
        );
      });

      final service = ReportsService(client: client);
      final result = await service.submitReview(
        token: 'admin-tok',
        incidentId: 7,
        action: 'reject',
        reason: '  Duplicate submission  ',
      );

      expect(capturedMethod, 'POST');
      expect(capturedPath, '/api/reviews/incidents/7/review/');
      expect(capturedAuth, 'Token admin-tok');
      expect(capturedBody, {
        'action': 'reject',
        'reason': 'Duplicate submission',
      });

      expect(result.incidentId, 7);
      expect(result.status, 'Pending Rejection');
      expect(result.rejectionCount, 1);
      expect(result.message, 'Rejection needs two admins - 1 of 2 so far.');
    });

    test('maps 400 and 409 detail string to IncidentException message', () async {
      for (final code in [400, 409]) {
        final client = MockClient((request) async {
          return http.Response(
            jsonEncode({'detail': 'This report is already finalized.'}),
            code,
          );
        });
        final service = ReportsService(client: client);

        await expectLater(
          service.submitReview(token: 'tok', incidentId: 1, action: 'approve'),
          throwsA(
            isA<IncidentException>().having(
              (e) => e.message,
              'message',
              'This report is already finalized.',
            ),
          ),
        );
      }
    });

    test('maps 400 reason list error to first reason message', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'reason': ['Rejection reason may not be blank.'],
          }),
          400,
        );
      });
      final service = ReportsService(client: client);

      await expectLater(
        service.submitReview(token: 'tok', incidentId: 1, action: 'reject', reason: ''),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'Rejection reason may not be blank.',
          ),
        ),
      );
    });

    test('maps 400 action list error to first action message', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'action': ['"invalid" is not a valid choice.'],
          }),
          400,
        );
      });
      final service = ReportsService(client: client);

      await expectLater(
        service.submitReview(token: 'tok', incidentId: 1, action: 'invalid'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            '"invalid" is not a valid choice.',
          ),
        ),
      );
    });

    test('falls back to generic message on non-JSON 400 or 409 error body', () async {
      for (final code in [400, 409]) {
        final client = MockClient((request) async {
          return http.Response('Bad Request plain text', code);
        });
        final service = ReportsService(client: client);

        await expectLater(
          service.submitReview(token: 'tok', incidentId: 1, action: 'approve'),
          throwsA(
            isA<IncidentException>().having(
              (e) => e.message,
              'message',
              'Please check the report and try again.',
            ),
          ),
        );
      }
    });

    test('maps 404 to report no longer exists message', () async {
      final client = MockClient((request) async => http.Response('Not Found', 404));
      final service = ReportsService(client: client);

      await expectLater(
        service.submitReview(token: 'tok', incidentId: 999, action: 'approve'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'This report no longer exists.',
          ),
        ),
      );
    });

    test('maps 401 to session expired friendly message', () async {
      final client = MockClient((request) async => http.Response('Unauthorized', 401));
      final service = ReportsService(client: client);

      await expectLater(
        service.submitReview(token: 'tok', incidentId: 1, action: 'approve'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'Your session has expired. Please log in again.',
          ),
        ),
      );
    });

    test('maps 403 to no-access friendly message', () async {
      final client = MockClient((request) async => http.Response('Forbidden', 403));
      final service = ReportsService(client: client);

      await expectLater(
        service.submitReview(token: 'tok', incidentId: 1, action: 'approve'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            "You don't have access to this screen.",
          ),
        ),
      );
    });

    test('maps timeout to friendly message without leaking raw exception', () async {
      final client = MockClient((request) async {
        throw TimeoutException('Future not completed');
      });
      final service = ReportsService(client: client);

      await expectLater(
        service.submitReview(token: 'tok', incidentId: 1, action: 'approve'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'The server took too long to respond.',
          ),
        ),
      );
    });

    test('maps network failure to friendly message without leaking raw exception', () async {
      final client = MockClient((request) async {
        throw const SocketException('Failed host lookup: 10.0.2.2');
      });
      final service = ReportsService(client: client);

      await expectLater(
        service.submitReview(token: 'tok', incidentId: 1, action: 'approve'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'Cannot reach the server. Check your internet.',
          ),
        ),
      );
    });
  });

  group('AdminIncident rejection getters', () {
    test('rejectionCount and inRejectionFlow reflect each status', () {
      const pending = AdminIncident(id: 1, status: 'Pending');
      expect(pending.rejectionCount, 0);
      expect(pending.inRejectionFlow, isFalse);

      const underReview = AdminIncident(id: 2, status: 'Under Review');
      expect(underReview.rejectionCount, 0);
      expect(underReview.inRejectionFlow, isFalse);

      const pendingRejection = AdminIncident(id: 3, status: 'Pending Rejection');
      expect(pendingRejection.rejectionCount, 1);
      expect(pendingRejection.inRejectionFlow, isTrue);

      const resolved = AdminIncident(id: 4, status: 'Resolved');
      expect(resolved.rejectionCount, 0);
      expect(resolved.inRejectionFlow, isFalse);

      const rejected = AdminIncident(id: 5, status: 'Rejected');
      expect(rejected.rejectionCount, 2);
      expect(rejected.inRejectionFlow, isTrue);
    });

    test('rejectionCount and inRejectionFlow ignore letter case and extra spaces', () {
      const messyPendingRejection = AdminIncident(id: 6, status: '  pending rejection  ');
      expect(messyPendingRejection.rejectionCount, 1);
      expect(messyPendingRejection.inRejectionFlow, isTrue);

      const messyRejected = AdminIncident(id: 7, status: '  rEjEcTeD ');
      expect(messyRejected.rejectionCount, 2);
      expect(messyRejected.inRejectionFlow, isTrue);

      const messyResolved = AdminIncident(id: 8, status: ' resolved ');
      expect(messyResolved.rejectionCount, 0);
      expect(messyResolved.inRejectionFlow, isFalse);
    });
  });

  group('AdminIncident.displayReporter', () {
    test('returns Anonymous Student when isAnonymous is true even with real username', () {
      const incident = AdminIncident(
        id: 1,
        status: 'Pending',
        isAnonymous: true,
        reportedBy: 99,
        reporterUsername: 'student_alice',
      );

      expect(incident.displayReporter, 'Anonymous Student');
    });

    test('returns reporterUsername for non-anonymous reports', () {
      const named = AdminIncident(
        id: 2,
        status: 'Pending',
        isAnonymous: false,
        reporterUsername: 'student_bob',
      );
      const nullAnonFlag = AdminIncident(
        id: 3,
        status: 'Pending',
        isAnonymous: null,
        reporterUsername: 'student_carol',
      );

      expect(named.displayReporter, 'student_bob');
      expect(nullAnonFlag.displayReporter, 'student_carol');
    });

    test('returns Unknown when reporterUsername is null, empty, or blank', () {
      const nullUser = AdminIncident(id: 4, status: 'Pending', isAnonymous: false);
      const emptyUser = AdminIncident(
        id: 5,
        status: 'Pending',
        isAnonymous: false,
        reporterUsername: '',
      );
      const blankUser = AdminIncident(
        id: 6,
        status: 'Pending',
        isAnonymous: false,
        reporterUsername: '   ',
      );

      expect(nullUser.displayReporter, 'Unknown');
      expect(emptyUser.displayReporter, 'Unknown');
      expect(blankUser.displayReporter, 'Unknown');
    });

    test('fromJson with is_anonymous true and real reporter_username gives Anonymous Student', () {
      final incident = AdminIncident.fromJson({
        'id': 7,
        'status': 'Pending',
        'is_anonymous': true,
        'reported_by': 123,
        'reporter_username': 'real_student_name',
      });

      expect(incident.displayReporter, 'Anonymous Student');
    });
  });

  group('ReportsService.pollAdminIncidents', () {
    test('sends no query parameter when updatedAfter is null and returns serverTime', () async {
      Uri? capturedUri;
      String? capturedAuth;

      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedAuth = request.headers['Authorization'];
        return http.Response(
          jsonEncode([
            {
              'id': 10,
              'status': 'Pending',
              'created_at': '2026-12-01T10:00:00Z',
            },
          ]),
          200,
          headers: {'x-server-time': '2026-12-01T10:05:00Z'},
        );
      });

      final service = ReportsService(client: client);
      final result = await service.pollAdminIncidents(token: 'poll-tok');

      expect(capturedAuth, 'Token poll-tok');
      expect(capturedUri?.path, '/api/incidents/admin/');
      expect(capturedUri?.hasQuery, isFalse);
      expect(result.incidents, hasLength(1));
      expect(result.incidents.first.id, 10);
      expect(result.serverTime, '2026-12-01T10:05:00Z');
    });

    test('encodes updatedAfter query parameter including plus sign', () async {
      Uri? capturedUri;

      final client = MockClient((request) async {
        capturedUri = request.url;
        return http.Response(
          jsonEncode({
            'results': [
              {
                'id': 20,
                'status': 'Resolved',
                'created_at': '2026-12-01T16:18:00Z',
              },
            ],
          }),
          200,
          headers: {'X-Server-Time': '2026-12-01T16:19:00Z'},
        );
      });

      final service = ReportsService(client: client);
      const timestamp = '2026-12-01T16:17:30+00:00';
      final result = await service.pollAdminIncidents(
        token: 'poll-tok',
        updatedAfter: timestamp,
      );

      expect(capturedUri?.queryParameters['updated_after'], timestamp);
      expect(capturedUri?.query, contains('%2B'));
      expect(result.incidents.map((i) => i.id).toList(), [20]);
      expect(result.serverTime, '2026-12-01T16:19:00Z');
    });

    test('returns null serverTime when X-Server-Time header is missing', () async {
      final client = MockClient((request) async {
        return http.Response(jsonEncode([]), 200);
      });

      final service = ReportsService(client: client);
      final result = await service.pollAdminIncidents(token: 'poll-tok');

      expect(result.incidents, isEmpty);
      expect(result.serverTime, isNull);
    });

    test('maps 401 to session expired friendly message', () async {
      final client = MockClient((request) async => http.Response('Unauthorized', 401));
      final service = ReportsService(client: client);

      await expectLater(
        service.pollAdminIncidents(token: 'expired', updatedAfter: '2026-12-01T00:00:00Z'),
        throwsA(
          isA<IncidentException>().having(
            (e) => e.message,
            'message',
            'Your session has expired. Please log in again.',
          ),
        ),
      );
    });
  });

  group('mergeAdminIncidents', () {
    test('replaces matching ids, adds new items, and sorts newest first', () {
      final existing = [
        AdminIncident(
          id: 1,
          status: 'Pending',
          createdAt: DateTime.utc(2026, 12, 1, 9, 0),
        ),
        AdminIncident(
          id: 2,
          status: 'Pending',
          createdAt: DateTime.utc(2026, 12, 1, 11, 0),
        ),
        const AdminIncident(
          id: 4,
          status: 'Pending',
          createdAt: null,
        ),
      ];
      final updates = [
        AdminIncident(
          id: 1,
          status: 'Resolved',
          createdAt: DateTime.utc(2026, 12, 1, 9, 0),
        ),
        AdminIncident(
          id: 3,
          status: 'Under Review',
          createdAt: DateTime.utc(2026, 12, 1, 12, 0),
        ),
      ];

      final merged = mergeAdminIncidents(existing, updates);

      expect(merged.map((i) => i.id).toList(), [3, 2, 1, 4]);
      expect(merged.firstWhere((i) => i.id == 1).status, 'Resolved');
      expect(merged.firstWhere((i) => i.id == 3).status, 'Under Review');
    });

    test('keeps existing items on empty update list and does not mutate inputs', () {
      final existing = [
        AdminIncident(
          id: 1,
          status: 'Pending',
          createdAt: DateTime.utc(2026, 12, 1, 8, 0),
        ),
        AdminIncident(
          id: 2,
          status: 'Under Review',
          createdAt: DateTime.utc(2026, 12, 1, 10, 0),
        ),
      ];
      final updates = <AdminIncident>[];

      final merged = mergeAdminIncidents(existing, updates);

      expect(merged.map((i) => i.id).toList(), [2, 1]);
      expect(existing.map((i) => i.id).toList(), [1, 2]);
      expect(updates, isEmpty);
      expect(identical(merged, existing), isFalse);
    });
  });
}
