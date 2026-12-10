import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/material.dart';
import '../config/constants.dart';
import '../config/theme.dart';

class StatusHistoryItem {
  final String status;
  final String? changedById;
  final String changedByName;
  final DateTime timestamp;
  final String? note;

  const StatusHistoryItem({
    required this.status,
    this.changedById,
    required this.changedByName,
    required this.timestamp,
    this.note,
  });

  Map<String, dynamic> toMap() => {
    'status': status,
    if (changedById != null) 'changedById': changedById,
    'changedByName': changedByName,
    'timestamp': timestamp.toIso8601String(),
    if (note != null) 'note': note,
  };

  factory StatusHistoryItem.fromMap(Map<String, dynamic> map) =>
      StatusHistoryItem(
        status: map['status'] as String? ?? 'Pending',
        changedById: map['changedById'] as String?,
        changedByName: map['changedByName'] as String? ?? 'System',
        timestamp: map['timestamp'] != null
            ? DateTime.tryParse(map['timestamp'].toString()) ?? DateTime.now()
            : DateTime.now(),
        note: map['note'] as String?,
      );
}

class CoReporter {
  final String reporterId;
  final String reporterName;
  final String reporterPhone;
  final DateTime reportedAt;
  final String note;
  final String? photoUrl;

  const CoReporter({
    required this.reporterId,
    required this.reporterName,
    required this.reporterPhone,
    required this.reportedAt,
    required this.note,
    this.photoUrl,
  });

  Map<String, dynamic> toMap() => {
    'reporterId': reporterId,
    'reporterName': reporterName,
    'reporterPhone': reporterPhone,
    'reportedAt': reportedAt.toIso8601String(),
    'note': note,
    'photoUrl': photoUrl,
  };

  factory CoReporter.fromMap(Map<String, dynamic> map) => CoReporter(
    reporterId: map['reporterId'] as String? ?? '',
    reporterName: map['reporterName'] as String? ?? 'Corroborating Citizen',
    reporterPhone: map['reporterPhone'] as String? ?? 'N/A',
    reportedAt: map['reportedAt'] != null
        ? DateTime.tryParse(map['reportedAt'].toString()) ?? DateTime.now()
        : DateTime.now(),
    note: map['note'] as String? ?? '',
    photoUrl: map['photoUrl'] as String?,
  );
}

class IncidentModel {
  final String id;
  final String reporterId;
  final String reporterName;
  final String reporterPhone;
  final String category;
  final String description;
  final String? photoUrl;
  final double latitude;
  final double longitude;
  final bool locationIsKnown;
  final String? address;
  final String barangay;
  final String city;
  final String status;
  final String priority;
  final String? assignedAgency;
  final String? assignedResponderId;
  final String? resolutionNotes;
  final bool isServerConfirmed;
  final List<StatusHistoryItem> statusHistory;
  final List<CoReporter> coReporters;
  final DateTime? incidentTime;
  final DateTime createdAt;
  final DateTime updatedAt;

  const IncidentModel({
    required this.id,
    required this.reporterId,
    required this.reporterName,
    required this.reporterPhone,
    required this.category,
    required this.description,
    this.photoUrl,
    required this.latitude,
    required this.longitude,
    this.locationIsKnown = true,
    this.address,
    required this.barangay,
    this.city = 'Iloilo City',
    this.status = AppConstants.statusPending,
    required this.priority,
    this.assignedAgency,
    this.assignedResponderId,
    this.resolutionNotes,
    this.isServerConfirmed = true,
    this.statusHistory = const [],
    this.coReporters = const [],
    this.incidentTime,
    required this.createdAt,
    required this.updatedAt,
  });

  int get totalReporters => 1 + coReporters.length;

  bool get hasValidLocation =>
      locationIsKnown &&
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;

  bool get isHighPriority =>
      priority == AppConstants.priorityHigh ||
      priority == AppConstants.priorityUrgent;

  Color get priorityColor {
    if (isHighPriority) return const Color(0xFFDC2626);
    return const Color(0xFF64748B);
  }

  Color get priorityBgColor {
    if (isHighPriority) return const Color(0xFFFEF2F2);
    return const Color(0xFFF1F5F9);
  }

  static String calculatePriority(String category, {bool isSevere = false}) {
    if (category == 'Fire') return AppConstants.priorityHigh;
    if (category == 'Flood' && isSevere) return AppConstants.priorityHigh;
    return AppConstants.priorityStandard;
  }

  IconData get categoryIcon {
    switch (category) {
      case 'Fire':
        return Icons.local_fire_department_rounded;
      case 'Flood':
        return Icons.water_damage_rounded;
      case 'Accident':
        return Icons.car_crash_rounded;
      case 'Hazard':
      default:
        return Icons.warning_amber_rounded;
    }
  }

  Color get categoryColor {
    switch (category) {
      case 'Fire':
        return AppTheme.fireRed;
      case 'Flood':
        return AppTheme.floodBlue;
      case 'Accident':
        return AppTheme.hazardOrange;
      case 'Hazard':
      default:
        return const Color(0xFFA855F7);
    }
  }

  Color get statusColor {
    switch (status) {
      case AppConstants.statusPending:
        return AppTheme.hazardOrange;
      case AppConstants.statusVerified:
        return const Color(0xFF38BDF8);
      case AppConstants.statusDispatched:
        return const Color(0xFF818CF8);
      case AppConstants.statusAcknowledged:
        return const Color(0xFF0EA5E9);
      case AppConstants.statusInProgress:
        return const Color(0xFFF97316);
      case AppConstants.statusResolved:
        return AppTheme.successGreen;
      case AppConstants.statusRejected:
      default:
        return const Color(0xFF64748B);
    }
  }

  IncidentModel copyWith({
    String? id,
    String? reporterId,
    String? reporterName,
    String? reporterPhone,
    String? category,
    String? description,
    String? photoUrl,
    double? latitude,
    double? longitude,
    bool? locationIsKnown,
    String? address,
    String? barangay,
    String? city,
    String? status,
    String? priority,
    String? assignedAgency,
    String? assignedResponderId,
    String? resolutionNotes,
    bool? isServerConfirmed,
    List<StatusHistoryItem>? statusHistory,
    List<CoReporter>? coReporters,
    DateTime? incidentTime,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return IncidentModel(
      id: id ?? this.id,
      reporterId: reporterId ?? this.reporterId,
      reporterName: reporterName ?? this.reporterName,
      reporterPhone: reporterPhone ?? this.reporterPhone,
      category: category ?? this.category,
      description: description ?? this.description,
      photoUrl: photoUrl ?? this.photoUrl,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      locationIsKnown: locationIsKnown ?? this.locationIsKnown,
      address: address ?? this.address,
      barangay: barangay ?? this.barangay,
      city: city ?? this.city,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      assignedAgency: assignedAgency ?? this.assignedAgency,
      assignedResponderId: assignedResponderId ?? this.assignedResponderId,
      resolutionNotes: resolutionNotes ?? this.resolutionNotes,
      isServerConfirmed: isServerConfirmed ?? this.isServerConfirmed,
      statusHistory: statusHistory ?? this.statusHistory,
      coReporters: coReporters ?? this.coReporters,
      incidentTime: incidentTime ?? this.incidentTime,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'reporterId': reporterId,
      'reporterName': reporterName,
      'reporterPhone': reporterPhone,
      'category': category,
      'description': description,
      'photoUrl': photoUrl,
      'latitude': latitude,
      'longitude': longitude,
      'locationIsKnown': locationIsKnown,
      'address': address,
      'barangay': barangay,
      'city': city,
      'status': status,
      'priority': priority,
      'assignedAgency': assignedAgency,
      'assignedResponderId': assignedResponderId,
      'resolutionNotes': resolutionNotes,
      'statusHistory': statusHistory.map((x) => x.toMap()).toList(),
      'coReporters': coReporters.map((x) => x.toMap()).toList(),
      if (incidentTime != null) 'incidentTime': incidentTime!.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  static DateTime? _parseNullableDateTime(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.tryParse(value.toString());
  }

  factory IncidentModel.fromMap(Map<String, dynamic> map) {
    final latitude = (map['latitude'] as num?)?.toDouble();
    final longitude = (map['longitude'] as num?)?.toDouble();
    return IncidentModel(
      id: map['id'] as String? ?? '',
      reporterId: map['reporterId'] as String? ?? '',
      reporterName: map['reporterName'] as String? ?? 'Concerned Citizen',
      reporterPhone: map['reporterPhone'] as String? ?? 'N/A',
      category: map['category'] as String? ?? 'Hazard',
      description: map['description'] as String? ?? '',
      photoUrl: map['photoUrl'] as String?,
      latitude: latitude ?? AppConstants.defaultLat,
      longitude: longitude ?? AppConstants.defaultLng,
      locationIsKnown:
          map['locationIsKnown'] as bool? ??
          (latitude != null && longitude != null),
      address: map['address'] as String?,
      barangay: map['barangay'] as String? ?? 'Iloilo City Proper',
      city: map['city'] as String? ?? 'Iloilo City',
      status: map['status'] as String? ?? AppConstants.statusPending,
      priority: map['priority'] as String? ?? AppConstants.priorityStandard,
      assignedAgency: map['assignedAgency'] as String?,
      assignedResponderId: map['assignedResponderId'] as String?,
      resolutionNotes: map['resolutionNotes'] as String?,
      isServerConfirmed: map['isServerConfirmed'] as bool? ?? true,
      statusHistory:
          (map['statusHistory'] as List<dynamic>?)
              ?.map(
                (x) => StatusHistoryItem.fromMap(
                  Map<String, dynamic>.from(x as Map),
                ),
              )
              .toList() ??
          [],
      coReporters:
          (map['coReporters'] as List<dynamic>?)
              ?.map(
                (x) => CoReporter.fromMap(Map<String, dynamic>.from(x as Map)),
              )
              .toList() ??
          [],
      incidentTime: _parseNullableDateTime(map['incidentTime']),
      createdAt: _parseNullableDateTime(map['createdAt']) ?? DateTime.now(),
      updatedAt: _parseNullableDateTime(map['updatedAt']) ?? DateTime.now(),
    );
  }
}
