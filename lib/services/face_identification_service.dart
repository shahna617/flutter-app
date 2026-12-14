import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/auth/auth_service.dart';
import 'embeddings_cache_service.dart';
import 'face_detection_service.dart';
import 'face_match_service.dart';
import 'face_recognition_service.dart';

/// What happened when we tried to identify the person in a report photo.
enum IdentificationStatus {
  /// A registered student is close enough to the face in the photo.
  matched,

  /// A face was found, but no registered student is close enough.
  noMatch,

  /// No face was found in the photo.
  noFace,

  /// The server has no registered faces yet, so nothing can be compared.
  noRegisteredFaces,
}

/// The result of [FaceIdentificationService.identify].
class FaceIdentification {
  final IdentificationStatus status;

  /// Set only when [status] is [IdentificationStatus.matched].
  final StudentEmbedding? student;

  /// Euclidean distance to [student]. Smaller means closer.
  final double? distance;

  /// 0.0 to 1.0. A rough indicator only, NOT a real probability.
  final double? confidence;

  const FaceIdentification({
    required this.status,
    this.student,
    this.distance,
    this.confidence,
  });
}

/// Thrown with a message that is safe to show on screen.
class FaceIdentificationException implements Exception {
  final String message;

  const FaceIdentificationException(this.message);

  @override
  String toString() => message;
}

/// Identifies the person in a report photo by chaining our face services:
/// download photo -> detect face -> make embedding -> match against students.
///
/// Usage (admin screen, after login):
///   final result = await FaceIdentificationService.shared
///       .identify(imageUrl: url, token: session.token!);
class FaceIdentificationService {
  FaceIdentificationService({
    EmbeddingsCacheService? cache,
    FaceDetectionService? detection,
    FaceRecognitionService? recognition,
    FaceMatchService? matcher,
    http.Client? client,
    this.threshold = FaceMatchService.defaultThreshold,
  })  : _cache = cache ?? EmbeddingsCacheService(),
        _detectionOverride = detection,
        _recognitionOverride = recognition,
        _matcher = matcher ?? FaceMatchService(),
        _client = client ?? http.Client();

  /// One shared instance, so the student embeddings are downloaded only once
  /// and the TFLite model is loaded only once.
  static final FaceIdentificationService shared = FaceIdentificationService();

  /// Starting guess only. Tune it with real photos of your classmates.
  final double threshold;

  final EmbeddingsCacheService _cache;
  final FaceMatchService _matcher;
  final http.Client _client;
  final FaceDetectionService? _detectionOverride;
  final FaceRecognitionService? _recognitionOverride;

  // Created only when first needed, so tests that never reach a photo do not
  // need the phone plugins.
  late final FaceDetectionService _detection =
      _detectionOverride ?? FaceDetectionService();
  late final FaceRecognitionService _recognition =
      _recognitionOverride ?? FaceRecognitionService();

  String? _cachedForToken;

  /// Turns a distance into a rough 0.0 to 1.0 score.
  /// Embeddings are normalized, so distance runs from 0 (same) to 2 (opposite).
  /// This is only for display. It is not the chance that the match is right.
  static double confidenceFromDistance(double distance) {
    return (1 - distance / 2).clamp(0.0, 1.0).toDouble();
  }

  /// Identifies the person in the photo at [imageUrl].
  /// Throws [FaceIdentificationException] with a message safe to show.
  Future<FaceIdentification> identify({
    required String imageUrl,
    required String token,
  }) async {
    await _ensureEmbeddings(token);
    final students = _cache.students;
    if (students.isEmpty) {
      return const FaceIdentification(
        status: IdentificationStatus.noRegisteredFaces,
      );
    }

    final photo = await _downloadToTempFile(imageUrl);
    try {
      final face = await _detection.detectLargestFace(photo.path);
      if (face == null) {
        return const FaceIdentification(status: IdentificationStatus.noFace);
      }

      final embedding =
          await _recognition.getEmbedding(photo.path, face.boundingBox);
      final best = _matcher.findBestMatch(
        embedding,
        students,
        threshold: threshold,
      );
      if (best == null) {
        return const FaceIdentification(status: IdentificationStatus.noMatch);
      }
      return FaceIdentification(
        status: IdentificationStatus.matched,
        student: best.student,
        distance: best.distance,
        confidence: confidenceFromDistance(best.distance),
      );
    } catch (_) {
      throw const FaceIdentificationException(
        'Could not analyse the photo. Try again.',
      );
    } finally {
      await _deleteTempFile(photo);
    }
  }

  /// Downloads the student embeddings the first time, and again if a
  /// different user (a different token) is logged in.
  Future<void> _ensureEmbeddings(String token) async {
    if (_cache.isLoaded && _cachedForToken == token) return;
    try {
      await _cache.fetchAndCache(token);
      _cachedForToken = token;
    } on AuthException catch (e) {
      throw FaceIdentificationException(e.message);
    }
  }

  Future<File> _downloadToTempFile(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const FaceIdentificationException('The photo link is not valid.');
    }

    // No Authorization header here: the photo lives on Cloudinary, and our
    // login token must never be sent to another website.
    final http.Response response;
    try {
      response = await _client.get(uri).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const FaceIdentificationException(
        'The photo took too long to download.',
      );
    } catch (_) {
      throw const FaceIdentificationException(
        'Could not download the photo. Check your internet.',
      );
    }
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      throw const FaceIdentificationException('Could not download the photo.');
    }

    final dir = await Directory.systemTemp.createTemp('guardly_face_');
    final file = File(
      '${dir.path}${Platform.pathSeparator}report_photo${_extension(uri.path)}',
    );
    await file.writeAsBytes(response.bodyBytes);
    return file;
  }

  String _extension(String path) {
    final dot = path.lastIndexOf('.');
    if (dot == -1) return '.jpg';
    final ext = path.substring(dot).toLowerCase();
    const allowed = ['.jpg', '.jpeg', '.png', '.webp'];
    return allowed.contains(ext) ? ext : '.jpg';
  }

  Future<void> _deleteTempFile(File file) async {
    try {
      await file.parent.delete(recursive: true);
    } catch (_) {
      // Temp files are cleaned up by the system anyway.
    }
  }
}
