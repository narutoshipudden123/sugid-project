import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart' show Color, IconData;

class FirebaseUnitsRepository {
  FirebaseUnitsRepository({
    required FirebaseFirestore firestore,
    required this._auth,
  }) : _units = firestore.collection('units'),
       _callLogs = firestore.collection('call_logs');

  final CollectionReference<Map<String, dynamic>> _units;
  final CollectionReference<Map<String, dynamic>> _callLogs;
  final FirebaseAuth _auth;

  Stream<List<Map<String, dynamic>>> watchUnits() {
    return _units.snapshots().map((snapshot) {
      return snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
    });
  }

  Stream<List<Map<String, dynamic>>> watchUnitsByAgency(String agency) {
    return _units.where('agency', isEqualTo: agency).snapshots().map((
      snapshot,
    ) {
      return snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
    });
  }

  Future<void> addUnit({
    required String name,
    required String type,
    required String agency,
    required String status,
    required String location,
    required String crew,
    required IconData icon,
    required Color color,
    String? assignedTo,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Sign in before adding a unit.');

    final reference = _units.doc();
    await reference.set({
      'id': reference.id,
      'name': name,
      'type': type,
      'agency': agency,
      'status': status,
      'location': location,
      'assignedTo': assignedTo ?? 'None',
      'crew': crew,
      'iconCodePoint': icon.codePoint,
      'iconFontFamily': icon.fontFamily,
      'iconFontPackage': icon.fontPackage,
      'colorValue': color.toARGB32(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'createdBy': user.uid,
    });
  }

  Future<void> updateUnitStatus({
    required String unitId,
    required String status,
    String? location,
    String? assignedTo,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Sign in before updating a unit.');

    final updates = <String, dynamic>{
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': user.uid,
    };
    if (location != null) updates['location'] = location;
    if (assignedTo != null) updates['assignedTo'] = assignedTo;

    await _units.doc(unitId).update(updates);
  }

  Future<void> deleteUnit(String unitId) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Sign in before deleting a unit.');
    await _units.doc(unitId).delete();
  }

  static String _requireBoundedField(
    String value, {
    required String fieldName,
    required int maxLength,
  }) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        value,
        fieldName,
        '$fieldName must not be empty.',
      );
    }
    if (trimmed.length > maxLength) {
      throw ArgumentError.value(
        value,
        fieldName,
        '$fieldName must be at most $maxLength characters.',
      );
    }
    return trimmed;
  }

  Future<void> addCallLog({
    required String callerName,
    required String callerPhone,
    required String category,
    required String priority,
    required String description,
    required String dispatcherName,
    String? incidentId,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.uid.trim().isEmpty) {
      throw StateError('Sign in before creating a call log.');
    }

    final normalizedCallerName = _requireBoundedField(
      callerName,
      fieldName: 'callerName',
      maxLength: 120,
    );
    final normalizedCallerPhone = _requireBoundedField(
      callerPhone,
      fieldName: 'callerPhone',
      maxLength: 40,
    );
    final normalizedCategory = _requireBoundedField(
      category,
      fieldName: 'category',
      maxLength: 60,
    );
    final normalizedPriority = _requireBoundedField(
      priority,
      fieldName: 'priority',
      maxLength: 40,
    );
    final normalizedDescription = _requireBoundedField(
      description,
      fieldName: 'description',
      maxLength: 1000,
    );
    final normalizedDispatcherName = _requireBoundedField(
      dispatcherName,
      fieldName: 'dispatcherName',
      maxLength: 120,
    );

    final trimmedIncidentId = incidentId?.trim();
    final normalizedIncidentId =
        trimmedIncidentId == null || trimmedIncidentId.isEmpty
        ? null
        : trimmedIncidentId;
    if (normalizedIncidentId != null && normalizedIncidentId.length > 120) {
      throw ArgumentError.value(
        incidentId,
        'incidentId',
        'incidentId must be at most 120 characters.',
      );
    }

    final reference = _callLogs.doc();
    await reference.set({
      'id': reference.id,
      'callerName': normalizedCallerName,
      'callerPhone': normalizedCallerPhone,
      'category': normalizedCategory,
      'priority': normalizedPriority,
      'description': normalizedDescription,
      'dispatcherId': user.uid,
      'dispatcherName': normalizedDispatcherName,
      'createdAt': FieldValue.serverTimestamp(),
      'incidentId': normalizedIncidentId,
    });
  }

  Stream<List<Map<String, dynamic>>> watchCallLogs() {
    return _callLogs.orderBy('createdAt', descending: true).snapshots().map((
      snapshot,
    ) {
      return snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
    });
  }
}
