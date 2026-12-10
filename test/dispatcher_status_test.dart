import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/config/theme.dart';
import 'package:sugid/models/incident_model.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/screens/dispatcher/dispatcher_dashboard.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/firebase_incident_repository.dart';
import 'package:sugid/services/firebase_units_repository.dart';
import 'package:sugid/services/incident_service.dart';

class _FakeDispatcherIncidentRepository extends Fake
    implements FirebaseIncidentRepository {
  _FakeDispatcherIncidentRepository(List<IncidentModel> initialIncidents)
    : _incidents = List<IncidentModel>.from(initialIncidents);

  final List<IncidentModel> _incidents;
  final StreamController<List<IncidentModel>> _controller =
      StreamController<List<IncidentModel>>.broadcast();

  @override
  bool isSignedInAs(UserModel user) => true;

  @override
  Stream<List<IncidentModel>> watchIncidents(UserModel user) async* {
    yield List<IncidentModel>.unmodifiable(_incidents);
    yield* _controller.stream;
  }

  Future<void> dispose() => _controller.close();
}

class _FakeUnitsRepository extends Fake implements FirebaseUnitsRepository {
  _FakeUnitsRepository({
    List<Map<String, dynamic>> callLogs = const <Map<String, dynamic>>[],
  }) : callLogs = List<Map<String, dynamic>>.unmodifiable(callLogs);

  final List<Map<String, dynamic>> callLogs;
  int addCallLogCallCount = 0;

  @override
  Stream<List<Map<String, dynamic>>> watchUnits() =>
      const Stream<List<Map<String, dynamic>>>.empty();

  @override
  Stream<List<Map<String, dynamic>>> watchCallLogs() =>
      Stream<List<Map<String, dynamic>>>.value(callLogs);

  @override
  Future<void> addCallLog({
    required String callerName,
    required String callerPhone,
    required String category,
    required String priority,
    required String description,
    required String dispatcherName,
    String? incidentId,
  }) async {
    addCallLogCallCount++;
  }
}

class _LocalIncidentService extends IncidentService {
  _LocalIncidentService(this._customIncidents);

  final List<IncidentModel> _customIncidents;

  @override
  List<IncidentModel> get allIncidents => List.unmodifiable(_customIncidents);
}

UserModel _dispatcherUser() => UserModel(
  uid: 'disp-001',
  email: 'dispatcher@iloilo.gov.test',
  fullName: 'Dispatcher One',
  role: 'dispatcher',
  isActive: true,
  createdAt: DateTime(2026, 12, 1),
);

IncidentModel _buildIncident({
  required String id,
  required String status,
  String? assignedAgency,
  String? resolutionNotes,
  List<StatusHistoryItem>? statusHistory,
}) => IncidentModel(
  id: id,
  reporterId: 'cit-001',
  reporterName: 'Maria Santos',
  reporterPhone: '+639171234567',
  category: 'Fire',
  description: 'Smoke observed from commercial building near Calle Real.',
  photoUrl: null,
  latitude: 10.7202,
  longitude: 122.5621,
  locationIsKnown: true,
  address: 'Calle Real, Iloilo City',
  barangay: 'City Proper - Calle Real',
  city: AppConstants.targetCity,
  status: status,
  priority: AppConstants.priorityHigh,
  assignedAgency: assignedAgency,
  resolutionNotes: resolutionNotes,
  statusHistory:
      statusHistory ??
      <StatusHistoryItem>[
        StatusHistoryItem(
          status: status,
          changedById: 'disp-001',
          changedByName: 'Dispatcher One',
          timestamp: DateTime(2026, 12, 6, 14, 0),
          note: 'Status set to $status.',
        ),
      ],
  createdAt: DateTime(2026, 12, 6, 14, 0),
  updatedAt: DateTime(2026, 12, 6, 14, 5),
);

Future<void> _pumpDispatcherDashboard(
  WidgetTester tester, {
  required List<IncidentModel> incidents,
  String initialRail = 'incidents',
  Size surfaceSize = const Size(1440, 900),
  _FakeUnitsRepository? unitsRepository,
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final dispatcher = _dispatcherUser();
  final authService = AuthService(useDemoSession: false)
    ..setCurrentUser(dispatcher);
  final authProvider = AuthProvider(authService);
  final repo = _FakeDispatcherIncidentRepository(incidents);
  final incidentProvider = IncidentProvider(
    IncidentService(),
    firebaseRepository: repo,
  )..setAuthenticatedUser(dispatcher);

  addTearDown(incidentProvider.dispose);
  addTearDown(repo.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
        ChangeNotifierProvider<IncidentProvider>.value(value: incidentProvider),
        Provider<FirebaseUnitsRepository>.value(
          value: unitsRepository ?? _FakeUnitsRepository(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: DispatcherDashboard(
          initialRail: initialRail,
          mapBuilder: (all, selected, onSelect) => Container(
            key: const Key('dispatcher-map-placeholder'),
            color: const Color(0xFFE2E8F0),
            alignment: Alignment.center,
            child: Text('Map (${all.length})'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('DispatcherDashboard P1.2-A status rendering and analytics', () {
    testWidgets(
      'renders all seven canonical statuses with correct labels and distinct styling',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Column(
                children: AppConstants.statuses
                    .map(
                      (status) => KeyedSubtree(
                        key: Key('tag-$status'),
                        child: DispatcherDashboard.buildStatusTag(status),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
        );

        for (final status in AppConstants.statuses) {
          final tagScope = find.byKey(Key('tag-$status'));
          expect(
            find.descendant(of: tagScope, matching: find.text(status.toUpperCase())),
            findsOneWidget,
          );
        }

        final ackScope = find.byKey(const Key('tag-Acknowledged'));
        final ackContainer = tester.widget<Container>(
          find.descendant(of: ackScope, matching: find.byType(Container)),
        );
        final ackDecoration = ackContainer.decoration! as BoxDecoration;
        final ackIcon = tester.widget<Icon>(
          find.descendant(of: ackScope, matching: find.byType(Icon)),
        );
        final ackText = tester.widget<Text>(
          find.descendant(of: ackScope, matching: find.byType(Text)),
        );

        expect(ackDecoration.color, const Color(0xFFE0F2FE));
        expect(
          (ackDecoration.border! as Border).top.color,
          const Color(0xFFBAE6FD),
        );
        expect(ackText.style?.color, const Color(0xFF0369A1));
        expect(ackIcon.color, const Color(0xFF0369A1));
        expect(ackIcon.icon, Icons.check_circle_outline_rounded);
        expect(ackIcon.icon, isNot(Icons.cancel_outlined));
        expect(ackDecoration.color, isNot(const Color(0xFFFEE2E2)));
        expect(ackText.style?.color, isNot(const Color(0xFFB91C1C)));

        final rejScope = find.byKey(const Key('tag-Rejected'));
        final rejContainer = tester.widget<Container>(
          find.descendant(of: rejScope, matching: find.byType(Container)),
        );
        final rejDecoration = rejContainer.decoration! as BoxDecoration;
        final rejIcon = tester.widget<Icon>(
          find.descendant(of: rejScope, matching: find.byType(Icon)),
        );
        final rejText = tester.widget<Text>(
          find.descendant(of: rejScope, matching: find.byType(Text)),
        );

        expect(rejDecoration.color, const Color(0xFFFEE2E2));
        expect(
          (rejDecoration.border! as Border).top.color,
          const Color(0xFFFECDD3),
        );
        expect(rejText.style?.color, const Color(0xFFB91C1C));
        expect(rejIcon.icon, Icons.cancel_outlined);
      },
    );

    testWidgets(
      'renders unknown status with neutral fallback in status tag and action bar',
      (tester) async {
        final unknownIncident = _buildIncident(
          id: 'INC-UNK-01',
          status: 'ArchivedLegacy',
        );

        await _pumpDispatcherDashboard(
          tester,
          incidents: <IncidentModel>[unknownIncident],
        );

        await tester.tap(find.textContaining('CITY PROPER - CALLE REAL'));
        await tester.pumpAndSettle();

        final tagText = tester.widget<Text>(find.text('ARCHIVEDLEGACY').first);
        expect(tagText.style?.color, const Color(0xFF475569));
        expect(tagText.style?.color, isNot(const Color(0xFFB91C1C)));
        expect(find.byIcon(Icons.help_outline_rounded), findsWidgets);

        expect(
          find.text('Incident Dismissed / Rejected as False Report'),
          findsNothing,
        );
        expect(find.text('Current status: ArchivedLegacy'), findsOneWidget);
      },
    );

    testWidgets(
      'displays Acknowledged incident in queue and detail panel without rejection styling',
      (tester) async {
        final ackIncident = _buildIncident(
          id: 'INC-ACK-01',
          status: AppConstants.statusAcknowledged,
          assignedAgency: AppConstants.canonicalAgencies.first,
        );

        await _pumpDispatcherDashboard(
          tester,
          incidents: <IncidentModel>[ackIncident],
        );

        await tester.tap(find.textContaining('CITY PROPER - CALLE REAL'));
        await tester.pumpAndSettle();

        final ackTagTexts = tester
            .widgetList<Text>(find.text('ACKNOWLEDGED'))
            .toList();
        expect(ackTagTexts, isNotEmpty);
        for (final text in ackTagTexts) {
          expect(text.style?.color, const Color(0xFF0369A1));
        }
        expect(find.byIcon(Icons.cancel_outlined), findsNothing);
        expect(
          find.text('Agency acknowledged — waiting for response to start'),
          findsOneWidget,
        );
      },
    );

    test('countActiveEmergencies excludes both Resolved and Rejected incidents', () {
      final incidents = <IncidentModel>[
        _buildIncident(id: 'INC-1', status: AppConstants.statusPending),
        _buildIncident(id: 'INC-2', status: AppConstants.statusVerified),
        _buildIncident(id: 'INC-3', status: AppConstants.statusDispatched),
        _buildIncident(id: 'INC-4', status: AppConstants.statusAcknowledged),
        _buildIncident(id: 'INC-5', status: AppConstants.statusInProgress),
        _buildIncident(id: 'INC-6', status: AppConstants.statusResolved),
        _buildIncident(id: 'INC-7', status: AppConstants.statusRejected),
      ];

      expect(DispatcherDashboard.countActiveEmergencies(incidents), 5);
    });

    testWidgets(
      'analytics workspace excludes Rejected and Resolved from Active Emergencies KPI',
      (tester) async {
        final incidents = <IncidentModel>[
          _buildIncident(id: 'INC-1', status: AppConstants.statusPending),
          _buildIncident(id: 'INC-2', status: AppConstants.statusAcknowledged),
          _buildIncident(id: 'INC-3', status: AppConstants.statusResolved),
          _buildIncident(
            id: 'INC-4',
            status: AppConstants.statusRejected,
            resolutionNotes: 'Duplicate false alarm.',
          ),
        ];

        await _pumpDispatcherDashboard(
          tester,
          incidents: incidents,
          initialRail: 'reports',
        );

        final activeCard = find.ancestor(
          of: find.text('Active Emergencies'),
          matching: find.byType(Container),
        );
        expect(
          find.descendant(of: activeCard.first, matching: find.text('2')),
          findsOneWidget,
        );
        final resolvedCard = find.ancestor(
          of: find.text('Resolved Incidents'),
          matching: find.byType(Container),
        );
        expect(
          find.descendant(of: resolvedCard.first, matching: find.text('1')),
          findsOneWidget,
        );
      },
    );
  });

  group('DispatcherDashboard P1.3.1 Verified Link action visibility (P2-05)', () {
    testWidgets(
      'hides unsupported Link button for Verified incident when Firebase-backed',
      (tester) async {
        final verifiedIncident = _buildIncident(
          id: 'INC-VER-FB-01',
          status: AppConstants.statusVerified,
        );

        await _pumpDispatcherDashboard(
          tester,
          incidents: <IncidentModel>[verifiedIncident],
        );

        await tester.tap(find.textContaining('CITY PROPER - CALLE REAL'));
        await tester.pumpAndSettle();

        expect(find.text('Set Priority & Assign Agency'), findsOneWidget);
        expect(find.text('Link'), findsNothing);
        expect(find.byIcon(Icons.merge_type_rounded), findsNothing);
      },
    );

    testWidgets(
      'preserves Link button for Verified incident in non-Firebase local mode',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final verifiedIncident = _buildIncident(
          id: 'INC-VER-LOCAL-01',
          status: AppConstants.statusVerified,
        );
        final dispatcher = _dispatcherUser();
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(dispatcher);
        final authProvider = AuthProvider(authService);
        final incidentProvider = IncidentProvider(
          _LocalIncidentService(<IncidentModel>[verifiedIncident]),
        );
        addTearDown(incidentProvider.dispose);
        expect(incidentProvider.usesFirebase, isFalse);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
              Provider<FirebaseUnitsRepository>.value(
                value: _FakeUnitsRepository(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: DispatcherDashboard(
                mapBuilder: (all, selected, onSelect) => Container(
                  key: const Key('dispatcher-map-placeholder'),
                  color: const Color(0xFFE2E8F0),
                  alignment: Alignment.center,
                  child: Text('Map (${all.length})'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('CITY PROPER - CALLE REAL'));
        await tester.pumpAndSettle();

        expect(find.text('Set Priority & Assign Agency'), findsOneWidget);
        expect(find.text('Link'), findsOneWidget);
        expect(find.byIcon(Icons.merge_type_rounded), findsOneWidget);
      },
    );
  });

  group('DispatcherDashboard DISP-03 Calls workspace Log Call safety', () {
    testWidgets(
      'disables Log Call button, prevents fabricated addCallLog writes, and explains unavailability',
      (tester) async {
        final unitsRepo = _FakeUnitsRepository();

        await _pumpDispatcherDashboard(
          tester,
          incidents: const <IncidentModel>[],
          initialRail: 'calls',
          unitsRepository: unitsRepo,
        );

        final logCallButtonFinder = find.byKey(
          const Key('dispatcher-log-call-button'),
        );
        expect(logCallButtonFinder, findsOneWidget);
        final button = tester.widget<ElevatedButton>(logCallButtonFinder);
        expect(button.onPressed, isNull);

        await tester.tap(logCallButtonFinder, warnIfMissed: false);
        await tester.pumpAndSettle();

        expect(unitsRepo.addCallLogCallCount, 0);
        expect(
          find.byKey(const Key('dispatcher-log-call-unavailable-notice')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Call logging is unavailable'),
          findsWidgets,
        );
      },
    );

    testWidgets(
      'preserves Firestore call-log display without writing sample data',
      (tester) async {
        final unitsRepo = _FakeUnitsRepository(
          callLogs: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'LOG-REAL-01',
              'callerName': 'Elena Reyes',
              'callerPhone': '+639178889999',
              'category': 'Fire',
              'priority': 'High',
              'description': 'Smoke reported near Molo Plaza',
              'dispatcherId': 'disp-001',
              'dispatcherName': 'Dispatcher One',
              'createdAt': Timestamp.fromDate(DateTime(2026, 12, 7, 9, 30)),
              'incidentId': 'INC-REAL-99',
            },
          ],
        );

        await _pumpDispatcherDashboard(
          tester,
          incidents: const <IncidentModel>[],
          initialRail: 'calls',
          unitsRepository: unitsRepo,
        );

        expect(find.text('Elena Reyes'), findsOneWidget);
        expect(find.text('Linked to INC-REAL-99'), findsOneWidget);
        expect(unitsRepo.addCallLogCallCount, 0);
      },
    );
  });

  group('DispatcherDashboard AUTH2-06 stream lifecycle and access guard', () {
    testWidgets(
      'cancels watchUnits and watchCallLogs subscriptions on dispose and handles stream errors safely',
      (tester) async {
        var unitsCancelled = false;
        var callLogsCancelled = false;
        final unitsController = StreamController<List<Map<String, dynamic>>>(
          onCancel: () {
            unitsCancelled = true;
          },
        );
        final callLogsController = StreamController<List<Map<String, dynamic>>>(
          onCancel: () {
            callLogsCancelled = true;
          },
        );

        final trackingRepo = _TrackingUnitsRepository(
          unitsStream: unitsController.stream,
          callLogsStream: callLogsController.stream,
        );

        await _pumpDispatcherDashboard(
          tester,
          incidents: const <IncidentModel>[],
          unitsRepository: trackingRepo,
        );

        expect(unitsCancelled, isFalse);
        expect(callLogsCancelled, isFalse);

        unitsController.addError(StateError('permission-denied'));
        callLogsController.addError(StateError('permission-denied'));
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pumpAndSettle();

        expect(unitsCancelled, isTrue);
        expect(callLogsCancelled, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'blocks unauthorized or inactive user and does not open Firestore unit/call-log streams',
      (tester) async {
        final trackingRepo = _TrackingUnitsRepository(
          unitsStream: const Stream<List<Map<String, dynamic>>>.empty(),
          callLogsStream: const Stream<List<Map<String, dynamic>>>.empty(),
        );
        final authService = AuthService(useDemoSession: false);
        final authProvider = AuthProvider(authService);
        final incidentProvider = IncidentProvider(IncidentService());
        addTearDown(incidentProvider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
              Provider<FirebaseUnitsRepository>.value(value: trackingRepo),
            ],
            child: const MaterialApp(home: DispatcherDashboard()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Dispatcher access unavailable'), findsOneWidget);
        expect(trackingRepo.watchUnitsCalls, 0);
        expect(trackingRepo.watchCallLogsCalls, 0);
      },
    );
  });

  group('DispatcherDashboard responsive analytics & lifecycle labels', () {
    testWidgets(
      'renders Analytics workspace on narrow mobile viewport without overflow',
      (tester) async {
        await _pumpDispatcherDashboard(
          tester,
          incidents: <IncidentModel>[
            _buildIncident(
              id: 'INC-DISP-ANA-1',
              status: AppConstants.statusPending,
            ),
            _buildIncident(
              id: 'INC-DISP-ANA-2',
              status: AppConstants.statusAcknowledged,
            ),
            _buildIncident(
              id: 'INC-DISP-ANA-3',
              status: AppConstants.statusResolved,
            ),
          ],
          initialRail: 'analytics',
          surfaceSize: const Size(480, 840),
        );

        expect(find.text('Total Incidents'), findsOneWidget);
        expect(find.text('Active Emergencies'), findsOneWidget);
        expect(find.text('Resolved Incidents'), findsOneWidget);
        expect(find.text('Export Incidents CSV'), findsOneWidget);
        expect(find.text('Export Call Logs CSV'), findsOneWidget);
        expect(find.text('INCIDENT DISTRIBUTION BY DISTRICT'), findsOneWidget);
        expect(find.text('SYSTEM AUDIT & DISPATCH TRAIL'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders Acknowledged distinctly from Rejected across all lifecycle statuses',
      (tester) async {
        await _pumpDispatcherDashboard(
          tester,
          incidents: <IncidentModel>[
            _buildIncident(id: 'INC-ST-1', status: AppConstants.statusPending),
            _buildIncident(id: 'INC-ST-2', status: AppConstants.statusVerified),
            _buildIncident(
              id: 'INC-ST-3',
              status: AppConstants.statusDispatched,
            ),
            _buildIncident(
              id: 'INC-ST-4',
              status: AppConstants.statusAcknowledged,
            ),
            _buildIncident(
              id: 'INC-ST-5',
              status: AppConstants.statusInProgress,
            ),
            _buildIncident(id: 'INC-ST-6', status: AppConstants.statusResolved),
            _buildIncident(id: 'INC-ST-7', status: AppConstants.statusRejected),
          ],
        );

        expect(find.text('INC-ST-4'), findsWidgets);
        await tester.tap(find.text('INC-ST-4').first);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Agency acknowledged'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Incident Dismissed / Rejected'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _TrackingUnitsRepository extends _FakeUnitsRepository {
  _TrackingUnitsRepository({
    required this.unitsStream,
    required this.callLogsStream,
  });

  final Stream<List<Map<String, dynamic>>> unitsStream;
  final Stream<List<Map<String, dynamic>>> callLogsStream;
  int watchUnitsCalls = 0;
  int watchCallLogsCalls = 0;

  @override
  Stream<List<Map<String, dynamic>>> watchUnits() {
    watchUnitsCalls++;
    return unitsStream;
  }

  @override
  Stream<List<Map<String, dynamic>>> watchCallLogs() {
    watchCallLogsCalls++;
    return callLogsStream;
  }
}
