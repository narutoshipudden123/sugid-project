import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../config/constants.dart';
import '../models/incident_model.dart';
import '../models/user_model.dart';

class FirebaseIncidentRepository {
  FirebaseIncidentRepository({
    required FirebaseFirestore firestore,
    required this._auth,
  }) : _firestore = firestore,
       _incidents = firestore.collection('incidents');

  final FirebaseFirestore _firestore;
  final CollectionReference<Map<String, dynamic>> _incidents;
  final FirebaseAuth _auth;

  bool isSignedInAs(UserModel user) => _auth.currentUser?.uid == user.uid;

  Stream<List<IncidentModel>> watchIncidents(UserModel user) {
    Query<Map<String, dynamic>> query = _incidents;
    switch (user.role) {
      case 'citizen':
        query = query.where('reporterId', isEqualTo: user.uid);
        break;
      case 'agency':
        final agency = user.department;
        if (agency == null || agency.trim().isEmpty) {
          throw StateError('The authenticated agency has no assigned agency.');
        }
        query = query.where('assignedAgency', isEqualTo: agency);
        break;
      case 'dispatcher':
      case 'admin':
        break;
      default:
        throw StateError('This account cannot view incidents.');
    }

    return query.snapshots(includeMetadataChanges: true).map((snapshot) {
      final incidents = snapshot.docs
          .map(
            (document) => IncidentModel.fromMap(
              _deserialize(
                document.data(),
                document.id,
                isServerConfirmed: !document.metadata.hasPendingWrites,
              ),
            ),
          )
          .toList();
      incidents.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return incidents;
    });
  }

  Map<String, dynamic> _deserialize(
    Map<String, dynamic> data,
    String documentId, {
    required bool isServerConfirmed,
  }) {
    DateTime parseDate(dynamic value) {
      if (value is Timestamp) return value.toDate();
      if (value is DateTime) return value;
      return DateTime.tryParse(value?.toString() ?? '') ?? DateTime.now();
    }

    final history = (data['statusHistory'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((entry) {
          final item = Map<String, dynamic>.from(entry);
          item['timestamp'] = parseDate(item['timestamp']);
          return item;
        })
        .toList();
    final coReporters = (data['coReporters'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((entry) {
          final item = Map<String, dynamic>.from(entry);
          item['reportedAt'] = parseDate(item['reportedAt']);
          return item;
        })
        .toList();

    return {
      ...data,
      'id': data['id'] as String? ?? documentId,
      'incidentTime': data['incidentTime'] != null
          ? parseDate(data['incidentTime'])
          : null,
      'createdAt': parseDate(data['createdAt']),
      'updatedAt': parseDate(data['updatedAt']),
      'statusHistory': history,
      'coReporters': coReporters,
      'isServerConfirmed': isServerConfirmed,
    };
  }

  Future<IncidentModel> submitIncident({
    required UserModel reporter,
    required String category,
    required String description,
    required String reporterPhone,
    required String barangay,
    required double latitude,
    required double longitude,
    required bool locationIsKnown,
    required String address,
    required String? photoUrl,
    required bool isSevere,
    required DateTime incidentTime,
    String? incidentId,
  }) async {
    if (_auth.currentUser?.uid != reporter.uid || !reporter.isCitizen) {
      throw StateError('Sign in as the reporting citizen before submitting.');
    }
    if (!AppConstants.categories.contains(category) ||
        description.trim().length < 10 ||
        description.trim().length > 1000) {
      throw ArgumentError(
        'Choose a valid incident category and provide a 10-1,000 character description.',
      );
    }
    if (!locationIsKnown ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError(
        'Select a valid incident location before submitting.',
      );
    }
    if (address.trim().isEmpty ||
        address.trim().length > 240 ||
        barangay.trim().isEmpty ||
        barangay.trim().length > 120) {
      throw ArgumentError('Provide valid incident location details.');
    }

    final reference = incidentId == null
        ? _incidents.doc()
        : _incidents.doc(incidentId);
    final now = DateTime.now();
    final incident = IncidentModel(
      id: reference.id,
      reporterId: reporter.uid,
      reporterName: reporter.fullName,
      reporterPhone: reporterPhone,
      category: category,
      description: description,
      photoUrl: photoUrl,
      latitude: latitude,
      longitude: longitude,
      locationIsKnown: locationIsKnown,
      address: address,
      barangay: barangay,
      city: AppConstants.targetCity,
      status: AppConstants.statusPending,
      priority: IncidentModel.calculatePriority(category, isSevere: isSevere),
      incidentTime: incidentTime,
      createdAt: now,
      updatedAt: now,
      statusHistory: [
        StatusHistoryItem(
          status: AppConstants.statusPending,
          changedById: reporter.uid,
          changedByName: reporter.fullName,
          timestamp: now,
          note: 'Incident report submitted.',
        ),
      ],
    );
    final data = _serialize(incident);
    data['incidentTime'] = Timestamp.fromDate(incidentTime);
    data['createdAt'] = FieldValue.serverTimestamp();
    data['updatedAt'] = FieldValue.serverTimestamp();
    data['statusHistory'] = [
      {
        ...incident.statusHistory.single.toMap(),
        'timestamp': Timestamp.fromDate(now),
      },
    ];
    try {
      await reference.set(data);
    } on FirebaseException catch (writeError) {
      if (incidentId != null && writeError.code == 'permission-denied') {
        final recovered = await _tryRecoverExistingSubmission(
          reference: reference,
          incidentId: reference.id,
          reporterId: reporter.uid,
          category: category,
          description: description,
          barangay: barangay,
          address: address,
          latitude: latitude,
          longitude: longitude,
          photoUrl: photoUrl,
        );
        if (recovered != null) {
          return recovered;
        }
      }
      rethrow;
    }
    await reference.get(const GetOptions(source: Source.server));
    return incident;
  }

  Future<IncidentModel?> _tryRecoverExistingSubmission({
    required DocumentReference<Map<String, dynamic>> reference,
    required String incidentId,
    required String reporterId,
    required String category,
    required String description,
    required String barangay,
    required String address,
    required double latitude,
    required double longitude,
    required String? photoUrl,
  }) async {
    try {
      final existing = await reference.get(
        const GetOptions(source: Source.server),
      );
      final existingData = existing.data();
      if (!existing.exists || existingData == null) {
        return null;
      }
      final recovered = IncidentModel.fromMap(
        _deserialize(
          existingData,
          existing.id,
          isServerConfirmed: !existing.metadata.hasPendingWrites,
        ),
      );
      if (!_matchesSubmittedIncident(
        recovered,
        incidentId: incidentId,
        reporterId: reporterId,
        category: category,
        description: description,
        barangay: barangay,
        address: address,
        latitude: latitude,
        longitude: longitude,
        photoUrl: photoUrl,
      )) {
        return null;
      }
      return recovered;
    } on Object {
      return null;
    }
  }

  bool _matchesSubmittedIncident(
    IncidentModel existing, {
    required String incidentId,
    required String reporterId,
    required String category,
    required String description,
    required String barangay,
    required String address,
    required double latitude,
    required double longitude,
    required String? photoUrl,
  }) {
    return existing.id == incidentId &&
        existing.reporterId == reporterId &&
        existing.category == category &&
        existing.description == description &&
        existing.barangay == barangay &&
        existing.address == address &&
        existing.photoUrl == photoUrl &&
        (existing.latitude - latitude).abs() <= 1e-6 &&
        (existing.longitude - longitude).abs() <= 1e-6;
  }

  Map<String, dynamic> _serialize(IncidentModel incident) => {
    ...incident.toMap(),
    if (incident.incidentTime != null)
      'incidentTime': Timestamp.fromDate(incident.incidentTime!),
    'createdAt': Timestamp.fromDate(incident.createdAt),
    'updatedAt': Timestamp.fromDate(incident.updatedAt),
    'statusHistory': incident.statusHistory
        .map(
          (entry) => {
            ...entry.toMap(),
            'timestamp': Timestamp.fromDate(entry.timestamp),
          },
        )
        .toList(),
    'coReporters': incident.coReporters
        .map(
          (reporter) => {
            ...reporter.toMap(),
            'reportedAt': Timestamp.fromDate(reporter.reportedAt),
          },
        )
        .toList(),
  };

  Future<void> verifyIncident({
    required String incidentId,
    required String priority,
    required String actorName,
    String? note,
  }) => _appendUpdate(
    incidentId: incidentId,
    actorName: actorName,
    status: AppConstants.statusVerified,
    priority: priority,
    note: note,
  );

  Future<void> rejectIncident({
    required String incidentId,
    required String reason,
    required String actorName,
  }) => _appendUpdate(
    incidentId: incidentId,
    actorName: actorName,
    status: AppConstants.statusRejected,
    resolutionNotes: reason,
    note: 'Incident rejected: $reason',
  );

  Future<void> dispatchAgency({
    required String incidentId,
    required String agencyName,
    required String? unitCode,
    String? priority,
    required String actorName,
    String? note,
  }) => _appendUpdate(
    incidentId: incidentId,
    actorName: actorName,
    status: AppConstants.statusDispatched,
    assignedAgency: agencyName,
    assignedResponderId: unitCode,
    priority: priority,
    note:
        note ??
        'Assigned to $agencyName${unitCode == null ? '' : ' ($unitCode)'}.',
  );

  Future<void> updateStatus({
    required String incidentId,
    required String status,
    required String actorName,
    String? note,
  }) => _appendUpdate(
    incidentId: incidentId,
    actorName: actorName,
    status: status,
    resolutionNotes: status == AppConstants.statusResolved ? note : null,
    note: note,
  );

  Future<void> _appendUpdate({
    required String incidentId,
    required String actorName,
    required String status,
    String? priority,
    String? assignedAgency,
    String? assignedResponderId,
    String? resolutionNotes,
    String? note,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Sign in before updating an incident.');
    final reference = _incidents.doc(incidentId);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (!snapshot.exists) {
        throw StateError('Incident $incidentId no longer exists.');
      }
      final previousStatus =
          snapshot.data()?['status'] as String? ?? AppConstants.statusPending;
      final existingHistory = List<Map<String, dynamic>>.from(
        (snapshot.data()?['statusHistory'] as List<dynamic>? ?? []).map(
          (item) => Map<String, dynamic>.from(item as Map),
        ),
      );
      final event = <String, dynamic>{
        'status': status,
        'changedById': user.uid,
        'changedByName': actorName,
        'timestamp': Timestamp.now(),
        if (note?.trim().isNotEmpty == true) 'note': note!.trim(),
      };
      final updates = <String, dynamic>{
        'status': status,
        'statusHistory': [...existingHistory, event],
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (priority != null) updates['priority'] = priority;
      if (assignedAgency != null) updates['assignedAgency'] = assignedAgency;
      if (assignedResponderId != null) {
        updates['assignedResponderId'] = assignedResponderId;
      }
      if (resolutionNotes != null) {
        updates['resolutionNotes'] = resolutionNotes.trim();
      }
      if (previousStatus == status && note?.trim().isEmpty != false) {
        throw StateError('Add a progress note before saving an update.');
      }
      transaction.update(reference, updates);
    });
  }
}
