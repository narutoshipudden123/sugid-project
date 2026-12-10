import 'dart:async';

import '../config/constants.dart';
import '../models/incident_model.dart';
import 'js_bridge_service.dart';

class IncidentService {
  final List<IncidentModel> _incidents = [];
  final _incidentStreamController =
      StreamController<List<IncidentModel>>.broadcast();

  IncidentService() {
    _seedInitialIloiloIncidents();
  }

  Stream<List<IncidentModel>> get incidentStream =>
      _incidentStreamController.stream;
  List<IncidentModel> get allIncidents => List.unmodifiable(_incidents);

  void _seedInitialIloiloIncidents() {
    final now = DateTime.now();

    _incidents.addAll([
      IncidentModel(
        id: 'INC-2026-101',
        reporterId: 'cit_iloilo_01',
        reporterName: 'Maria Santos',
        reporterPhone: '+63 917 123 4567',
        category: 'Fire',
        description: 'Smoke and open flames spotted on the 2nd floor of a commercial building along Megaworld Boulevard. Bystanders evacuating.',
        photoUrl: 'https://images.unsplash.com/photo-1542385151-efd9000785a0?w=600&auto=format&fit=crop&q=80',
        latitude: 10.7180,
        longitude: 122.5480,
        address: 'Megaworld Boulevard, Mandurriao',
        barangay: 'Mandurriao - Megaworld',
        city: 'Iloilo City',
        status: AppConstants.statusPending,
        priority: AppConstants.priorityHigh,
        createdAt: now.subtract(const Duration(minutes: 12)),
        updatedAt: now.subtract(const Duration(minutes: 12)),
        coReporters: [
          CoReporter(
            reporterId: 'cit_corroborator_01',
            reporterName: 'Ramon Reyes',
            reporterPhone: '+63 918 999 4433',
            reportedAt: now.subtract(const Duration(minutes: 8)),
            note: 'Smoke visible from Festive Walk mall side. Fire alarm actively sounding.',
          ),
        ],
        statusHistory: [
          StatusHistoryItem(
            status: AppConstants.statusPending,
            changedByName: 'Maria Santos',
            timestamp: now.subtract(const Duration(minutes: 12)),
            note: 'Emergency incident reported via SUGID mobile web.',
          ),
        ],
      ),
      IncidentModel(
        id: 'INC-2026-102',
        reporterId: 'cit_iloilo_02',
        reporterName: 'Carlos Dalisay',
        reporterPhone: '+63 918 333 4444',
        category: 'Flood',
        description: 'Knee-deep floodwaters rising fast along Quintin Salas street due to Jaro River overflow. Small vehicles cannot pass.',
        photoUrl: 'https://images.unsplash.com/photo-1547683905-f686c993aae5?w=600&auto=format&fit=crop&q=80',
        latitude: 10.7350,
        longitude: 122.5650,
        address: 'Near Jaro River Bank, Quintin Salas',
        barangay: 'Jaro - Quintin Salas',
        city: 'Iloilo City',
        status: AppConstants.statusVerified,
        priority: AppConstants.priorityHigh,
        createdAt: now.subtract(const Duration(minutes: 45)),
        updatedAt: now.subtract(const Duration(minutes: 25)),
        statusHistory: [
          StatusHistoryItem(
            status: AppConstants.statusPending,
            changedByName: 'Carlos Dalisay',
            timestamp: now.subtract(const Duration(minutes: 45)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusVerified,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(minutes: 25)),
            note:
                'CCTV feed and Barangay Tanod confirmation match flood level.',
          ),
        ],
      ),
      IncidentModel(
        id: 'INC-2026-103',
        reporterId: 'cit_iloilo_03',
        reporterName: 'Arlene Gonzaga',
        reporterPhone: '+63 922 777 8888',
        category: 'Accident',
        description: 'Two-motorcycle collision at intersection. One rider sustained head and arm injuries, conscious but in need of immediate ambulance.',
        photoUrl: 'https://images.unsplash.com/photo-1590674899484-d5640e854abe?w=600&auto=format&fit=crop&q=80',
        latitude: 10.7150,
        longitude: 122.5530,
        address: 'Diversion Road corner San Rafael',
        barangay: 'Mandurriao - Diversion Road',
        city: 'Iloilo City',
        status: AppConstants.statusDispatched,
        priority: AppConstants.priorityHigh,
        assignedAgency: 'Iloilo City Emergency Response (ICER)',
        assignedResponderId: 'ICER-MEDIC-04',
        createdAt: now.subtract(const Duration(minutes: 55)),
        updatedAt: now.subtract(const Duration(minutes: 15)),
        coReporters: [
          CoReporter(
            reporterId: 'cit_corroborator_02',
            reporterName: 'Juan dela Cruz',
            reporterPhone: '+63 928 333 1122',
            reportedAt: now.subtract(const Duration(minutes: 50)),
            note: 'Two motorcycles down on road, heavy traffic forming towards bridge.',
          ),
          CoReporter(
            reporterId: 'cit_corroborator_03',
            reporterName: 'Maria Santos',
            reporterPhone: '+63 917 123 4567',
            reportedAt: now.subtract(const Duration(minutes: 46)),
            note: 'Tanods assisting rider. Medic assistance urgently required.',
          ),
        ],
        statusHistory: [
          StatusHistoryItem(
            status: AppConstants.statusPending,
            changedByName: 'Arlene Gonzaga',
            timestamp: now.subtract(const Duration(minutes: 55)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusVerified,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(minutes: 35)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusDispatched,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(minutes: 15)),
            note: 'Dispatched ICER Ambulance Unit 04 from City Hall station.',
          ),
        ],
      ),
      IncidentModel(
        id: 'INC-2026-104',
        reporterId: 'cit_iloilo_04',
        reporterName: 'Joseph Tan',
        reporterPhone: '+63 905 111 2222',
        category: 'Hazard',
        description: 'Snapped overhead power cable sparking on sidewalk near public market. Pedestrian traffic diverted by barangay tanods.',
        latitude: 10.6970,
        longitude: 122.5420,
        address: 'Molo Boulevard near Plaza',
        barangay: 'Molo - Boulevard',
        city: 'Iloilo City',
        status: AppConstants.statusInProgress,
        priority: AppConstants.priorityStandard,
        assignedAgency: 'MORE Power Iloilo & PNP',
        assignedResponderId: 'MORE-CREW-12',
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(minutes: 40)),
        statusHistory: [
          StatusHistoryItem(
            status: AppConstants.statusPending,
            changedByName: 'Joseph Tan',
            timestamp: now.subtract(const Duration(hours: 2)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusDispatched,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(hours: 1, minutes: 30)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusInProgress,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(minutes: 40)),
            note: 'Technical linemen on site grounding lines.',
          ),
        ],
      ),
      IncidentModel(
        id: 'INC-2026-105',
        reporterId: 'cit_iloilo_05',
        reporterName: 'Vicente Cruz',
        reporterPhone: '+63 999 444 5555',
        category: 'Flood',
        description: 'High tide seawater surge entering residential alley. Waters have fully receded after tide change.',
        latitude: 10.7020,
        longitude: 122.5830,
        address: 'Bo. Obrero, Lapuz Wharf',
        barangay: 'Lapuz - Bo. Obrero',
        city: 'Iloilo City',
        status: AppConstants.statusResolved,
        priority: AppConstants.priorityStandard,
        assignedAgency: 'CDRRMO Iloilo Operations Center',
        resolutionNotes: 'Inspection conducted by Barangay CDRRMO committee. Alley cleared, no displaced families.',
        createdAt: now.subtract(const Duration(hours: 5)),
        updatedAt: now.subtract(const Duration(hours: 1)),
        statusHistory: [
          StatusHistoryItem(
            status: AppConstants.statusPending,
            changedByName: 'Vicente Cruz',
            timestamp: now.subtract(const Duration(hours: 5)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusResolved,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(hours: 1)),
            note:
                'Tide normalized, inspection report received from tanod team.',
          ),
        ],
      ),
      IncidentModel(
        id: 'INC-2026-106',
        reporterId: 'cit_iloilo_06',
        reporterName: 'Beatriz Montinola',
        reporterPhone: '+63 917 555 8899',
        category: 'Obstruction',
        description: 'Large acacia tree branch fell across two lanes after heavy thunderstorm winds. DPWH and CDRRMO cleared and reopened roadway.',
        photoUrl: 'https://images.unsplash.com/photo-1542601906990-b4d3fb778b09?w=600&auto=format&fit=crop&q=80',
        latitude: 10.7085,
        longitude: 122.5610,
        address: 'General Luna Street, City Proper',
        barangay: 'City Proper - General Luna',
        city: 'Iloilo City',
        status: AppConstants.statusResolved,
        priority: AppConstants.priorityStandard,
        assignedAgency: 'DPWH District Office & CDRRMO',
        resolutionNotes: 'Branch cut and hauled by clearing team. Street fully open to traffic.',
        createdAt: now.subtract(const Duration(hours: 8)),
        updatedAt: now.subtract(const Duration(hours: 2)),
        statusHistory: [
          StatusHistoryItem(
            status: AppConstants.statusPending,
            changedByName: 'Beatriz Montinola',
            timestamp: now.subtract(const Duration(hours: 8)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusDispatched,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(hours: 7)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusResolved,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(hours: 2)),
            note: 'Debris completely cleared from roadway.',
          ),
        ],
      ),
      IncidentModel(
        id: 'INC-2026-107',
        reporterId: 'cit_iloilo_07',
        reporterName: 'Ramon Villanueva',
        reporterPhone: '+63 920 888 1234',
        category: 'Medical',
        description: 'Elderly citizen collapsed near Plaza Libertad due to dehydration. ICER Emergency Medical team administered first aid and transported to St. Paul Hospital.',
        photoUrl: 'https://images.unsplash.com/photo-1516549655169-df83a0774514?w=600&auto=format&fit=crop&q=80',
        latitude: 10.6920,
        longitude: 122.5710,
        address: 'Plaza Libertad perimeter, City Proper',
        barangay: 'City Proper - Plaza Libertad',
        city: 'Iloilo City',
        status: AppConstants.statusResolved,
        priority: AppConstants.priorityHigh,
        assignedAgency: 'ICER EMS Response Unit',
        resolutionNotes:
            'Patient stabilized and accompanied by family at emergency room.',
        createdAt: now.subtract(const Duration(hours: 12)),
        updatedAt: now.subtract(const Duration(hours: 4)),
        statusHistory: [
          StatusHistoryItem(
            status: AppConstants.statusPending,
            changedByName: 'Ramon Villanueva',
            timestamp: now.subtract(const Duration(hours: 12)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusDispatched,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(hours: 11, minutes: 40)),
          ),
          StatusHistoryItem(
            status: AppConstants.statusResolved,
            changedByName: 'Dispatcher Dan Ramirez',
            timestamp: now.subtract(const Duration(hours: 4)),
            note: 'Patient received by triage doctor, vitals normal.',
          ),
        ],
      ),
    ]);

    _incidentStreamController.add(_incidents);
  }

  Future<IncidentModel> submitIncident({
    required String reporterId,
    required String reporterName,
    required String reporterPhone,
    required String category,
    required String description,
    required String barangay,
    double? latitude,
    double? longitude,
    bool locationIsKnown = true,
    String? address,
    String? photoUrl,
    bool isSevere = false,
    DateTime? incidentTime,
  }) async {
    await Future.delayed(const Duration(milliseconds: 600));

    final newId = 'INC-${DateTime.now().year}-${100 + _incidents.length + 1}';
    final initialPriority = IncidentModel.calculatePriority(
      category,
      isSevere: isSevere,
    );
    final submittedAt = DateTime.now();
    final occurredAt = incidentTime ?? submittedAt;

    final incident = IncidentModel(
      id: newId,
      reporterId: reporterId,
      reporterName: reporterName,
      reporterPhone: reporterPhone,
      category: category,
      description: description,
      photoUrl: photoUrl,
      latitude: latitude ?? AppConstants.defaultLat,
      longitude: longitude ?? AppConstants.defaultLng,
      locationIsKnown:
          locationIsKnown && latitude != null && longitude != null,
      address: address ?? barangay,
      barangay: barangay,
      city: AppConstants.targetCity,
      status: AppConstants.statusPending,
      priority: initialPriority,
      incidentTime: occurredAt,
      createdAt: submittedAt,
      updatedAt: submittedAt,
      statusHistory: [
        StatusHistoryItem(
          status: AppConstants.statusPending,
          changedByName: reporterName,
          timestamp: submittedAt,
          note: 'Report submitted by citizen via digital portal.',
        ),
      ],
    );

    _incidents.insert(0, incident);
    _incidentStreamController.add(_incidents);
    JsBridgeService.broadcastIncidentEvent('incident_created', newId);
    return incident;
  }

  Future<void> verifyIncident({
    required String incidentId,
    required String priority,
    required String dispatcherName,
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final index = _incidents.indexWhere((e) => e.id == incidentId);
    if (index == -1) return;

    final existing = _incidents[index];
    final now = DateTime.now();

    final updatedHistory = List<StatusHistoryItem>.from(existing.statusHistory)
      ..add(
        StatusHistoryItem(
          status: AppConstants.statusVerified,
          changedByName: dispatcherName,
          timestamp: now,
          note: notes ?? 'Incident verified by emergency dispatcher.',
        ),
      );

    _incidents[index] = existing.copyWith(
      status: AppConstants.statusVerified,
      priority: priority,
      updatedAt: now,
      statusHistory: updatedHistory,
    );

    _incidentStreamController.add(_incidents);
  }

  Future<void> rejectIncident({
    required String incidentId,
    required String reason,
    required String dispatcherName,
  }) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final index = _incidents.indexWhere((e) => e.id == incidentId);
    if (index == -1) return;

    final existing = _incidents[index];
    final now = DateTime.now();

    final updatedHistory = List<StatusHistoryItem>.from(existing.statusHistory)
      ..add(
        StatusHistoryItem(
          status: AppConstants.statusRejected,
          changedByName: dispatcherName,
          timestamp: now,
          note: 'Rejection reason: $reason',
        ),
      );

    _incidents[index] = existing.copyWith(
      status: AppConstants.statusRejected,
      resolutionNotes: 'Rejected: $reason',
      updatedAt: now,
      statusHistory: updatedHistory,
    );

    _incidentStreamController.add(_incidents);
  }

  Future<void> dispatchAgency({
    required String incidentId,
    required String agencyName,
    String? unitCode,
    required String dispatcherName,
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 400));
    final index = _incidents.indexWhere((e) => e.id == incidentId);
    if (index == -1) return;

    final existing = _incidents[index];
    final now = DateTime.now();

    final updatedHistory = List<StatusHistoryItem>.from(existing.statusHistory)
      ..add(
        StatusHistoryItem(
          status: AppConstants.statusDispatched,
          changedByName: dispatcherName,
          timestamp: now,
          note: notes ?? 'Dispatched $agencyName ($unitCode).',
        ),
      );

    _incidents[index] = existing.copyWith(
      status: AppConstants.statusDispatched,
      assignedAgency: agencyName,
      assignedResponderId: unitCode,
      updatedAt: now,
      statusHistory: updatedHistory,
    );

    _incidentStreamController.add(_incidents);
  }

  Future<void> updateIncidentStatus({
    required String incidentId,
    required String newStatus,
    required String userName,
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final index = _incidents.indexWhere((e) => e.id == incidentId);
    if (index == -1) return;

    final existing = _incidents[index];
    final now = DateTime.now();

    final updatedHistory = List<StatusHistoryItem>.from(existing.statusHistory)
      ..add(
        StatusHistoryItem(
          status: newStatus,
          changedByName: userName,
          timestamp: now,
          note: notes,
        ),
      );

    _incidents[index] = existing.copyWith(
      status: newStatus,
      resolutionNotes: newStatus == AppConstants.statusResolved
          ? notes
          : existing.resolutionNotes,
      updatedAt: now,
      statusHistory: updatedHistory,
    );

    _incidentStreamController.add(_incidents);
    JsBridgeService.broadcastIncidentEvent(
      'incident_status_changed',
      incidentId,
    );
  }

  Future<void> mergeDuplicateIncident({
    required String primaryIncidentId,
    required String duplicateIncidentId,
    required String dispatcherName,
    String? mergeNote,
  }) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final primaryIndex = _incidents.indexWhere(
      (e) => e.id == primaryIncidentId,
    );
    final dupIndex = _incidents.indexWhere((e) => e.id == duplicateIncidentId);
    if (primaryIndex == -1 || dupIndex == -1) return;

    final primary = _incidents[primaryIndex];
    final duplicate = _incidents[dupIndex];
    final now = DateTime.now();

    final newCoReporter = CoReporter(
      reporterId: duplicate.reporterId,
      reporterName: duplicate.reporterName,
      reporterPhone: duplicate.reporterPhone,
      reportedAt: duplicate.createdAt,
      note: duplicate.description,
      photoUrl: duplicate.photoUrl,
    );

    final updatedCoReporters = List<CoReporter>.from(primary.coReporters)
      ..add(newCoReporter);

    final updatedPrimaryHistory =
        List<StatusHistoryItem>.from(primary.statusHistory)..add(
          StatusHistoryItem(
            status: primary.status,
            changedByName: dispatcherName,
            timestamp: now,
            note:
                'Merged duplicate report #${duplicate.id} (${duplicate.reporterName}): ${mergeNote ?? 'Corroborating submission linked.'}',
          ),
        );

    _incidents[primaryIndex] = primary.copyWith(
      coReporters: updatedCoReporters,
      statusHistory: updatedPrimaryHistory,
      updatedAt: now,
    );

    final updatedDupHistory =
        List<StatusHistoryItem>.from(duplicate.statusHistory)..add(
          StatusHistoryItem(
            status: AppConstants.statusRejected,
            changedByName: dispatcherName,
            timestamp: now,
            note:
                'Linked as duplicate under primary incident #${primary.id}. Response units active under primary ticket.',
          ),
        );

    _incidents[dupIndex] = duplicate.copyWith(
      status: AppConstants.statusRejected,
      resolutionNotes: 'Duplicate submission linked to #${primary.id}',
      statusHistory: updatedDupHistory,
      updatedAt: now,
    );

    _incidentStreamController.add(_incidents);
  }
}
