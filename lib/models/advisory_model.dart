import 'package:flutter/material.dart';

class AdvisoryModel {
  final String id;
  final String title;
  final String content;
  final String severity;
  final List<String> targetBarangays;
  final String authorName;
  final DateTime publishedAt;
  final DateTime? expiresAt;
  final bool isActive;

  const AdvisoryModel({
    required this.id,
    required this.title,
    required this.content,
    this.severity = 'Warning',
    this.targetBarangays = const ['ALL'],
    required this.authorName,
    required this.publishedAt,
    this.expiresAt,
    this.isActive = true,
  });

  Color get severityColor {
    switch (severity) {
      case 'Warning':
        return const Color(0xFFEF4444);
      case 'Watch':
        return const Color(0xFFF59E0B);
      case 'Advisory':
      default:
        return const Color(0xFF0EA5E9);
    }
  }

  IconData get severityIcon {
    switch (severity) {
      case 'Warning':
        return Icons.emergency_rounded;
      case 'Watch':
        return Icons.warning_amber_rounded;
      case 'Advisory':
      default:
        return Icons.info_outline_rounded;
    }
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'content': content,
    'severity': severity,
    'targetBarangays': targetBarangays,
    'authorName': authorName,
    'publishedAt': publishedAt.toIso8601String(),
    'expiresAt': expiresAt?.toIso8601String(),
    'isActive': isActive,
  };

  factory AdvisoryModel.fromMap(Map<String, dynamic> map) => AdvisoryModel(
    id: map['id'] as String? ?? '',
    title: map['title'] as String? ?? 'Public Advisory',
    content: map['content'] as String? ?? '',
    severity: map['severity'] as String? ?? 'Warning',
    targetBarangays: (map['targetBarangays'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        ['ALL'],
    authorName: map['authorName'] as String? ?? 'CDRRMO Iloilo City',
    publishedAt: map['publishedAt'] != null
        ? DateTime.tryParse(map['publishedAt'].toString()) ?? DateTime.now()
        : DateTime.now(),
    expiresAt: map['expiresAt'] != null
        ? DateTime.tryParse(map['expiresAt'].toString())
        : null,
    isActive: map['isActive'] as bool? ?? true,
  );
}
