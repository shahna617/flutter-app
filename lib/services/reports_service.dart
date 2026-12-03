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

/// Fetches admin incident reports from the backend server.
class ReportsService {
  ReportsService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 30);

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

    try {
      final decoded = jsonDecode(response.body);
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

      incidents.sort((a, b) {
        final aDate = a.createdAt;
        final bDate = b.createdAt;
        if (aDate == null && bDate == null) return 0;
        if (aDate == null) return 1;
        if (bDate == null) return -1;
        return bDate.compareTo(aDate);
      });

      return incidents;
    } catch (_) {
      throw const IncidentException('Server error (unexpected response).');
    }
  }

  Never _handleErrorResponse(int statusCode) {
    if (statusCode == 401 || statusCode == 403) {
      throw const IncidentException('Your session has expired. Please log in again.');
    }
    throw IncidentException('Server error ($statusCode).');
  }
}
