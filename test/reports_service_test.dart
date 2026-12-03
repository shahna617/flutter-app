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

    test('maps 401 and 403 to session expired friendly message', () async {
      for (final code in [401, 403]) {
        final client = MockClient((request) async => http.Response('Unauthorized', code));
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
      }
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
}
