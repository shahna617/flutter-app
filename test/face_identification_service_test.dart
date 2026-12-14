import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:guardly_app/services/embeddings_cache_service.dart';
import 'package:guardly_app/services/face_identification_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('confidenceFromDistance', () {
    test('distance 0 is 1.0 and distance 2 is 0.0', () {
      expect(FaceIdentificationService.confidenceFromDistance(0), 1.0);
      expect(FaceIdentificationService.confidenceFromDistance(2), 0.0);
    });

    test('the default threshold 1.0 is 0.5', () {
      expect(FaceIdentificationService.confidenceFromDistance(1.0), 0.5);
    });

    test('values outside 0..2 are clamped', () {
      expect(FaceIdentificationService.confidenceFromDistance(-0.5), 1.0);
      expect(FaceIdentificationService.confidenceFromDistance(3), 0.0);
    });
  });

  group('FaceIdentificationService.identify', () {
    test('returns noRegisteredFaces when the server has no faces', () async {
      final service = FaceIdentificationService(
        cache: EmbeddingsCacheService(
          client: MockClient((_) async => http.Response(jsonEncode([]), 200)),
        ),
      );

      final result = await service.identify(
        imageUrl: 'https://example.com/photo.jpg',
        token: 'tok',
      );

      expect(result.status, IdentificationStatus.noRegisteredFaces);
      expect(result.student, isNull);
    });

    test('downloads embeddings once for the same token, again for a new one', () async {
      var calls = 0;
      final service = FaceIdentificationService(
        cache: EmbeddingsCacheService(
          client: MockClient((_) async {
            calls++;
            return http.Response(jsonEncode([]), 200);
          }),
        ),
      );
      const url = 'https://example.com/photo.jpg';

      await service.identify(imageUrl: url, token: 'admin-a');
      await service.identify(imageUrl: url, token: 'admin-a');
      expect(calls, 1);

      await service.identify(imageUrl: url, token: 'admin-b');
      expect(calls, 2);
    });

    test('turns a 403 from the server into a friendly exception', () async {
      final service = FaceIdentificationService(
        cache: EmbeddingsCacheService(
          client: MockClient((_) async => http.Response('Forbidden', 403)),
        ),
      );

      await expectLater(
        service.identify(imageUrl: 'https://example.com/p.jpg', token: 'tok'),
        throwsA(
          isA<FaceIdentificationException>().having(
            (e) => e.message,
            'message',
            'You do not have access to student face data.',
          ),
        ),
      );
    });

    test('rejects a photo link that is not a real URL', () async {
      final service = FaceIdentificationService(
        cache: EmbeddingsCacheService(
          client: MockClient((_) async => http.Response(
                jsonEncode([
                  {
                    'id': 1,
                    'name': 'A',
                    'department': 'CS',
                    'register_number': 'R1',
                    'face_embedding': List<double>.filled(192, 0.1),
                  },
                ]),
                200,
              )),
        ),
      );

      await expectLater(
        service.identify(imageUrl: 'not a url', token: 'tok'),
        throwsA(
          isA<FaceIdentificationException>().having(
            (e) => e.message,
            'message',
            'The photo link is not valid.',
          ),
        ),
      );
    });
  });
}
