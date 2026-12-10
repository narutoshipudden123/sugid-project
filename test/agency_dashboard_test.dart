import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/models/incident_model.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/screens/agency/agency_dashboard.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/firebase_incident_repository.dart';
import 'package:sugid/services/incident_service.dart';

class _StatusUpdateCall {
  const _StatusUpdateCall({
    required this.incidentId,
    required this.status,
    required this.actorName,
    required this.note,
  });

  final String incidentId;
  final String status;
  final String actorName;
  final String? note;
}

class _FakeAgencyIncidentRepository extends Fake
    implements FirebaseIncidentRepository {
  _FakeAgencyIncidentRepository(List<IncidentModel> initialIncidents)
    : _incidents = List<IncidentModel>.from(initialIncidents);

  final List<IncidentModel> _incidents;
  final StreamController<List<IncidentModel>> _controller =
      StreamController<List<IncidentModel>>.broadcast();
  final List<_StatusUpdateCall> updateCalls = <_StatusUpdateCall>[];
  Completer<void>? pendingUpdateCompleter;

  void emitIncidents(List<IncidentModel> incidents) {
    _incidents
      ..clear()
      ..addAll(incidents);
    _controller.add(List<IncidentModel>.unmodifiable(_incidents));
  }

  @override
  bool isSignedInAs(UserModel user) => true;

  @override
  Stream<List<IncidentModel>> watchIncidents(UserModel user) async* {
    yield List<IncidentModel>.unmodifiable(_incidents);
    yield* _controller.stream;
  }

  @override
  Future<void> updateStatus({
    required String incidentId,
    required String status,
    required String actorName,
    String? note,
  }) async {
    updateCalls.add(
      _StatusUpdateCall(
        incidentId: incidentId,
        status: status,
        actorName: actorName,
        note: note,
      ),
    );
    if (pendingUpdateCompleter != null) {
      await pendingUpdateCompleter!.future;
    }
  }

  Future<void> dispose() => _controller.close();
}

UserModel _agencyUser({
  required String uid,
  required String agency,
  String fullName = 'BFP Duty Officer',
}) => UserModel(
  uid: uid,
  email: 'ops@agency.test',
  fullName: fullName,
  role: 'agency',
  department: agency,
  isActive: true,
  createdAt: DateTime(2026, 12, 1),
);

IncidentModel _buildIncident({
  String id = 'INC-BFP-100',
  String? assignedAgency = 'Bureau of Fire Protection (BFP Iloilo)',
  String? assignedResponderId = 'BFP-TRUCK-02',
  String status = AppConstants.statusDispatched,
  String priority = AppConstants.priorityHigh,
  String description =
      'Thick smoke and visible flames from the second floor near Jaro Plaza.',
  String? photoUrl =
      'https://storage.example.com/incident_photos/INC-BFP-100/cit_1.jpg',
  String reporterName = 'Maria Santos',
  String reporterPhone = '+639171234567',
  String? resolutionNotes,
  List<StatusHistoryItem>? statusHistory,
}) => IncidentModel(
  id: id,
  reporterId: 'cit-001',
  reporterName: reporterName,
  reporterPhone: reporterPhone,
  category: 'Fire',
  description: description,
  photoUrl: photoUrl,
  latitude: 10.7250,
  longitude: 122.5580,
  locationIsKnown: true,
  address: 'Lopez Jaena St., Jaro',
  barangay: 'Jaro - Plaza Rizal',
  city: AppConstants.targetCity,
  status: status,
  priority: priority,
  assignedAgency: assignedAgency,
  assignedResponderId: assignedResponderId,
  resolutionNotes: resolutionNotes,
  statusHistory:
      statusHistory ??
      <StatusHistoryItem>[
        StatusHistoryItem(
          status: AppConstants.statusPending,
          changedById: 'cit-001',
          changedByName: 'Maria Santos',
          timestamp: DateTime(2026, 12, 6, 14, 10),
          note: 'Incident report submitted.',
        ),
        StatusHistoryItem(
          status: AppConstants.statusDispatched,
          changedById: 'disp-001',
          changedByName: 'Dispatcher One',
          timestamp: DateTime(2026, 12, 6, 14, 15),
          note: 'Assigned to BFP Iloilo (BFP-TRUCK-02).',
        ),
      ],
  createdAt: DateTime(2026, 12, 6, 14, 10),
  updatedAt: DateTime(2026, 12, 6, 14, 15),
);

Future<void> _pumpAgencyDashboard(
  WidgetTester tester, {
  required UserModel agencyUser,
  required _FakeAgencyIncidentRepository repository,
  Size surfaceSize = const Size(1280, 900),
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final authService = AuthService(useDemoSession: false);
  authService.setCurrentUser(agencyUser);
  final authProvider = AuthProvider(authService);
  final incidentProvider = IncidentProvider(
    IncidentService(),
    firebaseRepository: repository,
  )..setAuthenticatedUser(agencyUser);

  addTearDown(incidentProvider.dispose);
  addTearDown(repository.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
        ChangeNotifierProvider<IncidentProvider>.value(value: incidentProvider),
      ],
      child: MaterialApp(
        home: AgencyDashboard(
          mapBuilder: (incidents, selected, onSelect) => Container(
            key: const Key('agency-map-placeholder'),
            color: const Color(0xFFCBD5E1),
            alignment: Alignment.center,
            child: Text('Map (${incidents.length})'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  const bfpAgency = 'Bureau of Fire Protection (BFP Iloilo)';
  const icerAgency = 'Iloilo City Emergency Response (ICER)';
  const pnpAgency = 'Philippine National Police (ICPO)';

  group('AgencyDashboard P1.1 incident details and guards', () {
    testWidgets(
      'displays description, photoUrl, reporter contact, priority, assigned unit, and status history',
      (tester) async {
        final incident = _buildIncident();
        final repo = _FakeAgencyIncidentRepository(<IncidentModel>[incident]);

        await _pumpAgencyDashboard(
          tester,
          agencyUser: _agencyUser(uid: 'bfp-1', agency: bfpAgency),
          repository: repo,
        );

        expect(
          find.byKey(const Key('agency-incident-details-card')),
          findsOneWidget,
        );
        expect(find.text(incident.description), findsOneWidget);
        expect(find.text('High Priority'), findsOneWidget);
        expect(find.text('Maria Santos'), findsWidgets);
        expect(find.text('+639171234567'), findsOneWidget);
        expect(find.text('BFP-TRUCK-02'), findsOneWidget);
        expect(find.text('Status history'), findsOneWidget);
        expect(find.text('Incident report submitted.'), findsOneWidget);
        expect(
          find.text('Assigned to BFP Iloilo (BFP-TRUCK-02).'),
          findsOneWidget,
        );

        final photoWidget = tester.widget<Image>(
          find.byKey(const Key('agency-incident-photo')),
        );
        expect(photoWidget.image, isA<NetworkImage>());
        expect((photoWidget.image as NetworkImage).url, incident.photoUrl);
      },
    );

    testWidgets(
      'handles missing/invalid photoUrl gracefully and omits unavailable assigned unit without inventing values',
      (tester) async {
        final incident = _buildIncident(
          photoUrl: 'not-a-valid-url',
          assignedResponderId: null,
        );
        final repo = _FakeAgencyIncidentRepository(<IncidentModel>[incident]);

        await _pumpAgencyDashboard(
          tester,
          agencyUser: _agencyUser(uid: 'bfp-1', agency: bfpAgency),
          repository: repo,
        );

        expect(find.byKey(const Key('agency-incident-photo')), findsNothing);
        expect(find.text('No evidence photo available.'), findsOneWidget);
        expect(find.text('Assigned unit / responder'), findsNothing);
        expect(find.textContaining('UNIT-'), findsNothing);
      },
    );

    testWidgets(
      'replaces hardcoded ICER empty state with the authenticated agency name',
      (tester) async {
        final repo = _FakeAgencyIncidentRepository(const <IncidentModel>[]);

        await _pumpAgencyDashboard(
          tester,
          agencyUser: _agencyUser(uid: 'bfp-1', agency: bfpAgency),
          repository: repo,
        );

        expect(
          find.text('No incidents assigned to $bfpAgency yet.'),
          findsWidgets,
        );
        expect(
          find.text('No incidents assigned to ICER yet.'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'preserves agency isolation by hiding incidents assigned to other agencies',
      (tester) async {
        final bfpIncident = _buildIncident(
          id: 'INC-BFP-201',
          assignedAgency: bfpAgency,
          description: 'BFP kitchen fire report on Calle Real.',
        );
        final icerIncident = _buildIncident(
          id: 'INC-ICER-202',
          assignedAgency: icerAgency,
          description: 'ICER confidential medical emergency.',
        );
        final pnpIncident = _buildIncident(
          id: 'INC-PNP-203',
          assignedAgency: pnpAgency,
          description: 'ICPO traffic hazard report.',
        );
        final repo = _FakeAgencyIncidentRepository(<IncidentModel>[
          bfpIncident,
          icerIncident,
          pnpIncident,
        ]);

        await _pumpAgencyDashboard(
          tester,
          agencyUser: _agencyUser(uid: 'bfp-1', agency: bfpAgency),
          repository: repo,
        );

        expect(find.text('Fire · INC-BFP-201'), findsWidgets);
        expect(find.text(bfpIncident.description), findsOneWidget);
        expect(find.textContaining('INC-ICER-202'), findsNothing);
        expect(find.text(icerIncident.description), findsNothing);
        expect(find.textContaining('INC-PNP-203'), findsNothing);
      },
    );

    testWidgets(
      'disables status action buttons while update is in flight and prevents duplicate submissions',
      (tester) async {
        final incident = _buildIncident(status: AppConstants.statusDispatched);
        final completer = Completer<void>();
        addTearDown(() {
          if (!completer.isCompleted) {
            completer.complete();
          }
        });
        final repo = _FakeAgencyIncidentRepository(<IncidentModel>[incident])
          ..pendingUpdateCompleter = completer;

        await _pumpAgencyDashboard(
          tester,
          agencyUser: _agencyUser(uid: 'bfp-1', agency: bfpAgency),
          repository: repo,
        );

        final ackButtonFinder = find.widgetWithText(FilledButton, 'Acknowledge');
        await tester.ensureVisible(ackButtonFinder);
        await tester.pumpAndSettle();
        await tester.tap(ackButtonFinder);
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).last, 'En route now.');
        await tester.tap(find.widgetWithText(FilledButton, 'Save update'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(repo.updateCalls, hasLength(1));
        expect(repo.updateCalls.single.status, AppConstants.statusAcknowledged);
        expect(repo.updateCalls.single.note, 'En route now.');
        expect(find.text('Saving update...'), findsOneWidget);

        final disabledButton = tester.widget<FilledButton>(ackButtonFinder);
        expect(disabledButton.onPressed, isNull);

        await tester.tap(ackButtonFinder, warnIfMissed: false);
        await tester.pump();
        expect(repo.updateCalls, hasLength(1));

        completer.complete();
        await tester.pumpAndSettle();

        expect(find.text('Saving update...'), findsNothing);
        expect(
          find.text('Incident ${incident.id} updated: Acknowledged.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'preserves InProgress progress-note and resolution workflows with required note validation',
      (tester) async {
        final incident = _buildIncident(status: AppConstants.statusInProgress);
        final repo = _FakeAgencyIncidentRepository(<IncidentModel>[incident]);

        await _pumpAgencyDashboard(
          tester,
          agencyUser: _agencyUser(uid: 'bfp-1', agency: bfpAgency),
          repository: repo,
        );

        final resolveButton = find.widgetWithText(
          FilledButton,
          'Resolve incident',
        );
        await tester.ensureVisible(resolveButton);
        await tester.pumpAndSettle();
        await tester.tap(resolveButton);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Save update'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(repo.updateCalls, isEmpty);

        await tester.enterText(
          find.byType(TextField).last,
          'Fire fully extinguished; scene cleared.',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Save update'));
        await tester.pumpAndSettle();

        expect(repo.updateCalls, hasLength(1));
        expect(repo.updateCalls.single.status, AppConstants.statusResolved);
        expect(
          repo.updateCalls.single.note,
          'Fire fully extinguished; scene cleared.',
        );
      },
    );

    testWidgets('renders cleanly on mobile viewport without layout overflow', (
      tester,
    ) async {
      final incident = _buildIncident(
        resolutionNotes: 'Area secured by responding crew.',
      );
      final repo = _FakeAgencyIncidentRepository(<IncidentModel>[incident]);

      await _pumpAgencyDashboard(
        tester,
        agencyUser: _agencyUser(uid: 'bfp-1', agency: bfpAgency),
        repository: repo,
        surfaceSize: const Size(390, 844),
      );

      expect(tester.takeException(), isNull);
      expect(find.text(incident.description), findsOneWidget);
      expect(find.text('Area secured by responding crew.'), findsOneWidget);
    });

    testWidgets(
      'AUTH2-06 blocks inactive agency user and non-canonical agency department',
      (tester) async {
        final repo = _FakeAgencyIncidentRepository(const <IncidentModel>[]);
        addTearDown(repo.dispose);

        for (final invalidUser in [
          UserModel(
            uid: 'agency-inactive',
            email: 'ops@agency.test',
            fullName: 'Inactive Officer',
            role: 'agency',
            department: bfpAgency,
            isActive: false,
            createdAt: DateTime(2026, 12, 1),
          ),
          UserModel(
            uid: 'agency-legacy',
            email: 'ops@agency.test',
            fullName: 'Legacy Officer',
            role: 'agency',
            department: 'BFP',
            isActive: true,
            createdAt: DateTime(2026, 12, 1),
          ),
        ]) {
          final authService = AuthService(useDemoSession: false)
            ..setCurrentUser(invalidUser);
          final incidentProvider = IncidentProvider(
            IncidentService(),
            firebaseRepository: repo,
          );
          addTearDown(incidentProvider.dispose);

          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(
                  value: AuthProvider(authService),
                ),
                ChangeNotifierProvider<IncidentProvider>.value(
                  value: incidentProvider,
                ),
              ],
              child: const MaterialApp(home: AgencyDashboard()),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Agency access unavailable'), findsOneWidget);
        }
      },
    );
  });
}
