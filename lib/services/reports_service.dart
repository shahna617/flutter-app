import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/auth/auth_service.dart';
import 'incident_service.dart' show IncidentException;

/// Represents an incident report returned by the admin list endpoint.
///
/// Separate from [Incident] so admin-only metadata (reporter, rejection
/// reviewers, updated timestamp) can be parsed defensively.
class AdminIncident {
  final int id;
  final String? category;
  final String? description;
  final String? locationText;
  final String? imageUrl;
  final bool? isAnonymous;
  final String status;
  final String? rejectionReason;
  final int? firstRejectedBy;
  final String? firstRejectedByUsername;
  final int? secondRejectedBy;
  final String? secondRejectedByUsername;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final int? reportedBy;
  final String? reporterUsername;

  const AdminIncident({
    required this.id,
    this.category,
    this.description,
    this.locationText,
    this.imageUrl,
    this.isAnonymous,
    required this.status,
    this.rejectionReason,
    this.firstRejectedBy,
    this.firstRejectedByUsername,
    this.secondRejectedBy,
    this.secondRejectedByUsername,
    this.createdAt,
    this.updatedAt,
    this.reportedBy,
    this.reporterUsername,
  });

  int get rejectionCount {
    switch (status.trim().toLowerCase()) {
      case 'pending rejection':
        return 1;
      case 'rejected':
        return 2;
      default:
        return 0;
    }
  }

  bool get inRejectionFlow => rejectionCount > 0;

  String get displayReporter {
    if (isAnonymous == true) return 'Anonymous Student';
    final username = reporterUsername;
    if (username != null && username.trim().isNotEmpty) {
      return username;
    }
    return 'Unknown';
  }

  /// Creates an [AdminIncident] from JSON, treating all fields except
  /// [id] and [status] as nullable.
  factory AdminIncident.fromJson(Map<String, dynamic> json) {
    return AdminIncident(
      id: (json['id'] as num).toInt(),
      category: _asString(json['category']),
      description: _asString(json['description']),
      locationText: _asString(json['location_text']),
      imageUrl: _asString(json['image_url']),
      isAnonymous: json['is_anonymous'] is bool ? json['is_anonymous'] as bool : null,
      status: json['status'] as String,
      rejectionReason: _asString(json['rejection_reason']),
      firstRejectedBy: _asInt(json['first_rejected_by']),
      firstRejectedByUsername: _asString(json['first_rejected_by_username']),
      secondRejectedBy: _asInt(json['second_rejected_by']),
      secondRejectedByUsername: _asString(json['second_rejected_by_username']),
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
      reportedBy: _asInt(json['reported_by']),
      reporterUsername: _asString(json['reporter_username']),
    );
  }

  static String? _asString(dynamic value) {
    if (value == null) return null;
    if (value is String) return value;
    return value.toString();
  }

  static int? _asInt(dynamic value) {
    if (value is num) return value.toInt();
    return null;
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }
}

/// Result returned after an admin review action succeeds.
class ReviewResult {
  final int incidentId;
  final String status;
  final int rejectionCount;
  final String message;

  const ReviewResult({
    required this.incidentId,
    required this.status,
    required this.rejectionCount,
    required this.message,
  });

  factory ReviewResult.fromJson(Map<String, dynamic> json) {
    final incidentId = json['incident_id'];
    final status = json['status'];
    final rejectionCount = json['rejection_count'];
    final message = json['message'];

    if (incidentId is! num || status is! String || status.isEmpty) {
      throw const FormatException('Unexpected review response');
    }

    return ReviewResult(
      incidentId: incidentId.toInt(),
      status: status,
      rejectionCount: rejectionCount is num ? rejectionCount.toInt() : 0,
      message: message is String ? message : '',
    );
  }
}

/// Result returned by polling the admin incident list endpoint.
class AdminPollResult {
  final List<AdminIncident> incidents;
  final String? serverTime;

  const AdminPollResult({
    required this.incidents,
    this.serverTime,
  });
}

int _compareAdminIncidentsNewestFirst(AdminIncident a, AdminIncident b) {
  final aDate = a.createdAt;
  final bDate = b.createdAt;
  if (aDate == null && bDate == null) return 0;
  if (aDate == null) return 1;
  if (bDate == null) return -1;
  return bDate.compareTo(aDate);
}

/// Merges [updates] into [existing] by id and returns a new list sorted newest
/// first by [AdminIncident.createdAt] without mutating either input list.
List<AdminIncident> mergeAdminIncidents(
  List<AdminIncident> existing,
  List<AdminIncident> updates,
) {
  final byId = <int, AdminIncident>{
    for (final incident in existing) incident.id: incident,
  };
  for (final incident in updates) {
    byId[incident.id] = incident;
  }
  final merged = byId.values.toList();
  merged.sort(_compareAdminIncidentsNewestFirst);
  return merged;
}

/// Fetches admin incident reports from the backend server.
class ReportsService {
  ReportsService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  // Render cold starts can take a while; give the backend 60 seconds.
  static const Duration _timeout = Duration(seconds: 60);
  static const Duration _pollTimeout = Duration(seconds: 30);

  /// Fetches all incident reports for admins, sorted newest first by [AdminIncident.createdAt].
  Future<List<AdminIncident>> fetchAdminIncidents({required String token}) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            Uri.parse('${AuthService.baseUrl}/api/incidents/admin/'),
            headers: {
              'Authorization': 'Token $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const IncidentException('The server took too long to respond.');
    } catch (_) {
      throw const IncidentException('Cannot reach the server. Check your internet.');
    }

    if (response.statusCode != 200) {
      _handleErrorResponse(response.statusCode);
    }

    return _parseAdminIncidentList(response.body);
  }

  /// Polls admin incident reports, optionally filtering by [updatedAfter], and
  /// returns both the parsed incidents and the `X-Server-Time` header value.
  Future<AdminPollResult> pollAdminIncidents({
    required String token,
    String? updatedAfter,
  }) async {
    final baseUri = Uri.parse('${AuthService.baseUrl}/api/incidents/admin/');
    final uri = updatedAfter != null
        ? baseUri.replace(queryParameters: {'updated_after': updatedAfter})
        : baseUri;

    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: {
              'Authorization': 'Token $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(_pollTimeout);
    } on TimeoutException {
      throw const IncidentException('The server took too long to respond.');
    } catch (_) {
      throw const IncidentException('Cannot reach the server. Check your internet.');
    }

    if (response.statusCode != 200) {
      _handleErrorResponse(response.statusCode);
    }

    final incidents = _parseAdminIncidentList(response.body);
    final serverTime = _extractHeaderCaseInsensitive(
      response.headers,
      'x-server-time',
    );
    return AdminPollResult(incidents: incidents, serverTime: serverTime);
  }

  List<AdminIncident> _parseAdminIncidentList(String responseBody) {
    try {
      final decoded = jsonDecode(responseBody);
      final List<dynamic> items;
      if (decoded is List) {
        items = decoded;
      } else if (decoded is Map<String, dynamic> && decoded['results'] is List) {
        items = decoded['results'] as List<dynamic>;
      } else {
        throw const FormatException('Unexpected response structure');
      }

      final incidents = items
          .map((item) => AdminIncident.fromJson(item as Map<String, dynamic>))
          .toList();

      incidents.sort(_compareAdminIncidentsNewestFirst);
      return incidents;
    } catch (_) {
      throw const IncidentException('Server error (unexpected response).');
    }
  }

  String? _extractHeaderCaseInsensitive(
    Map<String, String> headers,
    String targetName,
  ) {
    final normalizedTarget = targetName.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == normalizedTarget) {
        final trimmed = entry.value.trim();
        return trimmed.isNotEmpty ? trimmed : null;
      }
    }
    return null;
  }

  /// Submits an admin review action (`approve`, `request_more_info`, or `reject`).
  Future<ReviewResult> submitReview({
    required String token,
    required int incidentId,
    required String action,
    String? reason,
  }) async {
    final body = <String, dynamic>{
      'action': action,
    };
    if (action == 'reject') {
      body['reason'] = (reason ?? '').trim();
    }

    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('${AuthService.baseUrl}/api/reviews/incidents/$incidentId/review/'),
            headers: {
              'Authorization': 'Token $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const IncidentException('The server took too long to respond.');
    } catch (_) {
      throw const IncidentException('Cannot reach the server. Check your internet.');
    }

    if (response.statusCode != 200) {
      _handleReviewErrorResponse(response.statusCode, response.body);
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Unexpected response structure');
      }
      return ReviewResult.fromJson(decoded);
    } catch (_) {
      throw const IncidentException('Server error (unexpected response).');
    }
  }

  Never _handleErrorResponse(int statusCode) {
    if (statusCode == 401) {
      throw const IncidentException('Your session has expired. Please log in again.');
    }
    if (statusCode == 403) {
      throw const IncidentException("You don't have access to this screen.");
    }
    throw IncidentException('Server error ($statusCode).');
  }

  Never _handleReviewErrorResponse(int statusCode, String responseBody) {
    if (statusCode == 401) {
      throw const IncidentException('Your session has expired. Please log in again.');
    }
    if (statusCode == 403) {
      throw const IncidentException("You don't have access to this screen.");
    }
    if (statusCode == 404) {
      throw const IncidentException('This report no longer exists.');
    }
    if (statusCode == 400 || statusCode == 409) {
      throw IncidentException(_extractReviewErrorMessage(responseBody));
    }
    throw IncidentException('Server error ($statusCode).');
  }

  String _extractReviewErrorMessage(String responseBody) {
    const fallback = 'Please check the report and try again.';
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) {
        return fallback;
      }

      final detail = decoded['detail'];
      if (detail is String && detail.trim().isNotEmpty) {
        return detail;
      }

      final reasonMessage = _firstFieldError(decoded['reason']);
      if (reasonMessage != null) {
        return reasonMessage;
      }

      final actionMessage = _firstFieldError(decoded['action']);
      if (actionMessage != null) {
        return actionMessage;
      }
    } catch (_) {
      // Non-JSON error body falls back to generic message.
    }
    return fallback;
  }

  String? _firstFieldError(dynamic fieldValue) {
    if (fieldValue is List && fieldValue.isNotEmpty) {
      final first = fieldValue.first;
      if (first is String && first.trim().isNotEmpty) {
        return first;
      }
    }
    return null;
  }
}
