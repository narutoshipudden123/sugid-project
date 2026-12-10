import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/config/theme.dart';
import 'package:sugid/models/incident_model.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/advisory_provider.dart';
import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/screens/agency/agency_dashboard.dart';
import 'package:sugid/screens/citizen/emergency_resources_screen.dart';
import 'package:sugid/screens/home/home_screen.dart';
import 'package:sugid/services/advisory_service.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/firebase_incident_repository.dart';
import 'package:sugid/services/incident_service.dart';

class _FakeCitizenIncidentRepository extends Fake
    implements FirebaseIncidentRepository {
  _FakeCitizenIncidentRepository(List<IncidentModel> initialIncidents)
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

class _PendingCitizenIncidentRepository extends Fake
    implements FirebaseIncidentRepository {
  final StreamController<List<IncidentModel>> controller =
      StreamController<List<IncidentModel>>.broadcast();

  @override
  bool isSignedInAs(UserModel user) => true;

  @override
  Stream<List<IncidentModel>> watchIncidents(UserModel user) =>
      controller.stream;

  Future<void> dispose() => controller.close();
}

UserModel _citizenUser() => UserModel(
  uid: 'cit-001',
  email: 'citizen@auth.sugid.ph',
  fullName: 'Maria Santos',
  phoneNumber: '+639171234567',
  role: 'citizen',
  barangay: 'Jaro - Plaza Rizal',
  isActive: true,
  createdAt: DateTime(2026, 12, 1),
);

IncidentModel _buildCitizenIncident({
  required String id,
  required String status,
  required String description,
  String? resolutionNotes,
}) => IncidentModel(
  id: id,
  reporterId: 'cit-001',
  reporterName: 'Maria Santos',
  reporterPhone: '+639171234567',
  category: 'Fire',
  description: description,
  photoUrl: null,
  latitude: 10.7250,
  longitude: 122.5580,
  locationIsKnown: true,
  address: 'Lopez Jaena St., Jaro',
  barangay: 'Jaro - Plaza Rizal',
  city: AppConstants.targetCity,
  status: status,
  priority: AppConstants.priorityHigh,
  resolutionNotes: resolutionNotes,
  createdAt: DateTime(2026, 12, 6, 14, 10),
  updatedAt: DateTime(2026, 12, 6, 14, 20),
);

Future<void> _pumpCitizenActivityTab(
  WidgetTester tester, {
  required List<IncidentModel> incidents,
}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final citizen = _citizenUser();
  final authService = AuthService(useDemoSession: false)
    ..setCurrentUser(citizen);
  final authProvider = AuthProvider(authService);
  final repo = _FakeCitizenIncidentRepository(incidents);
  final incidentProvider = IncidentProvider(
    IncidentService(),
    firebaseRepository: repo,
  )..setAuthenticatedUser(citizen);
  final advisoryProvider = AdvisoryProvider(AdvisoryService());

  addTearDown(incidentProvider.dispose);
  addTearDown(repo.dispose);
  addTearDown(advisoryProvider.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
        ChangeNotifierProvider<IncidentProvider>.value(value: incidentProvider),
        ChangeNotifierProvider<AdvisoryProvider>.value(value: advisoryProvider),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const HomeScreen(initialNavIndex: 1),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('HomeScreen P1.2-A Activity tab filtering and notes', () {
    testWidgets(
      'excludes both Rejected and Resolved incidents from Active count and Active filter',
      (tester) async {
        final incidents = <IncidentModel>[
          _buildCitizenIncident(
            id: 'INC-ACT-1',
            status: AppConstants.statusPending,
            description: 'Pending active fire incident report.',
          ),
          _buildCitizenIncident(
            id: 'INC-ACT-2',
            status: AppConstants.statusAcknowledged,
            description: 'Acknowledged active fire incident report.',
          ),
          _buildCitizenIncident(
            id: 'INC-RES-3',
            status: AppConstants.statusResolved,
            description: 'Resolved fire incident report.',
            resolutionNotes: 'Scene cleared by BFP crew.',
          ),
          _buildCitizenIncident(
            id: 'INC-REJ-4',
            status: AppConstants.statusRejected,
            description: 'Rejected false alarm report.',
            resolutionNotes: 'Outside Iloilo City jurisdiction.',
          ),
        ];

        await _pumpCitizenActivityTab(tester, incidents: incidents);

        expect(find.text('Active / Dispatched (2)'), findsOneWidget);
        expect(find.text('Resolved History (1)'), findsOneWidget);

        await tester.tap(find.text('Active / Dispatched (2)'));
        await tester.pumpAndSettle();

        expect(find.text('Pending active fire incident report.'), findsOneWidget);
        expect(
          find.text('Acknowledged active fire incident report.'),
          findsOneWidget,
        );
        expect(find.text('Resolved fire incident report.'), findsNothing);
        expect(find.text('Rejected false alarm report.'), findsNothing);

        final resolvedFilter = find.text('Resolved History (1)');
        await tester.ensureVisible(resolvedFilter);
        await tester.pumpAndSettle();
        await tester.tap(resolvedFilter);
        await tester.pumpAndSettle();

        expect(find.text('Resolved fire incident report.'), findsOneWidget);
        expect(find.text('Rejected false alarm report.'), findsNothing);
      },
    );

    testWidgets(
      'displays Rejection Reason with rejection styling for Rejected incidents and preserves Resolution card for Resolved incidents',
      (tester) async {
        final incidents = <IncidentModel>[
          _buildCitizenIncident(
            id: 'INC-RES-10',
            status: AppConstants.statusResolved,
            description: 'Resolved fire report.',
            resolutionNotes: 'Fire extinguished completely.',
          ),
          _buildCitizenIncident(
            id: 'INC-REJ-11',
            status: AppConstants.statusRejected,
            description: 'Rejected report.',
            resolutionNotes: 'Duplicate prank submission.',
          ),
        ];

        await _pumpCitizenActivityTab(tester, incidents: incidents);

        final rejectionCard = find.byKey(
          const Key('activity-rejection-reason-INC-REJ-11'),
        );
        expect(rejectionCard, findsOneWidget);
        expect(
          find.text('Rejection Reason: Duplicate prank submission.'),
          findsOneWidget,
        );
        expect(
          find.text('Resolution: Duplicate prank submission.'),
          findsNothing,
        );
        final rejContainer = tester.widget<Container>(rejectionCard);
        expect(
          (rejContainer.decoration! as BoxDecoration).color,
          const Color(0xFFFEF2F2),
        );
        expect(
          find.descendant(
            of: rejectionCard,
            matching: find.byIcon(Icons.cancel_rounded),
          ),
          findsOneWidget,
        );

        final resolutionCard = find.byKey(
          const Key('activity-resolution-note-INC-RES-10'),
        );
        expect(resolutionCard, findsOneWidget);
        expect(
          find.text('Resolution: Fire extinguished completely.'),
          findsOneWidget,
        );
        final resContainer = tester.widget<Container>(resolutionCard);
        expect(
          (resContainer.decoration! as BoxDecoration).color,
          const Color(0xFFECFDF5),
        );
        expect(
          find.descendant(
            of: resolutionCard,
            matching: find.byIcon(Icons.task_alt_rounded),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('UI-01A Citizen Dashboard Safety, Demo Removal, Loading & Layout', () {
    test(
      'IncidentProvider returns empty list when Firebase repository is configured and signed out, while preserving non-Firebase demo mode',
      () {
        final repo = _FakeCitizenIncidentRepository(const <IncidentModel>[]);
        addTearDown(repo.dispose);

        final firebaseModeProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        );
        addTearDown(firebaseModeProvider.dispose);
        expect(firebaseModeProvider.isFirebaseConfigured, isTrue);
        expect(firebaseModeProvider.allIncidents, isEmpty);

        final demoProvider = IncidentProvider(IncidentService());
        addTearDown(demoProvider.dispose);
        expect(demoProvider.isFirebaseConfigured, isFalse);
        expect(demoProvider.allIncidents, isNotEmpty);
      },
    );

    testWidgets(
      'signed-out Firebase Home and Activity tabs show honest sign-in prompts with zero fake incidents',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final authProvider = AuthProvider(AuthService(useDemoSession: false));
        final repo = _FakeCitizenIncidentRepository(const <IncidentModel>[]);
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        );
        final advisoryProvider = AdvisoryProvider(AdvisoryService());
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(repo.dispose);
        addTearDown(advisoryProvider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
              ChangeNotifierProvider<AdvisoryProvider>.value(
                value: advisoryProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HomeScreen(initialNavIndex: 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Your Resolved Reports'), findsOneWidget);
        expect(find.text('Public Resolved Feed'), findsNothing);
        expect(find.byKey(const Key('home-signed-out-reports-card')), findsOneWidget);
        expect(find.byKey(const Key('home-sign-in-button')), findsOneWidget);
        expect(find.textContaining('Obstruction'), findsNothing);
        expect(find.textContaining('Medical'), findsNothing);

        await tester.tap(find.text('Activity'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('activity-signed-out-card')), findsOneWidget);
        expect(find.byKey(const Key('activity-sign-in-button')), findsOneWidget);
        expect(find.text('Total Logged'), findsNothing);
        expect(find.text('Under Dispatch'), findsNothing);
      },
    );

    testWidgets(
      'pending first Firebase snapshot shows loading indicators, empty snapshot shows empty state, and stream errors render sync banner',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = _citizenUser();
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final authProvider = AuthProvider(authService);
        final pendingRepo = _PendingCitizenIncidentRepository();
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: pendingRepo,
        )..setAuthenticatedUser(citizen);
        final advisoryProvider = AdvisoryProvider(AdvisoryService());
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(pendingRepo.dispose);
        addTearDown(advisoryProvider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
              ChangeNotifierProvider<AdvisoryProvider>.value(
                value: advisoryProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HomeScreen(initialNavIndex: 0),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const Key('home-resolved-loading')), findsOneWidget);
        expect(
          find.text('None of your submitted reports have been resolved yet.'),
          findsNothing,
        );

        await tester.tap(find.text('Activity'));
        await tester.pump();
        expect(find.byKey(const Key('activity-loading')), findsOneWidget);

        pendingRepo.controller.add(const <IncidentModel>[]);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('activity-loading')), findsNothing);
        expect(find.text('No Incidents in this Category'), findsOneWidget);

        pendingRepo.controller.addError(StateError('offline'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Could not load live incidents'), findsOneWidget);
      },
    );

    testWidgets(
      'resolved incident cards with long canonical agency names render without overflow at 360px width',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = _citizenUser();
        final resolvedIncidents = <IncidentModel>[
          IncidentModel(
            id: 'INC-RES-BFP',
            reporterId: citizen.uid,
            reporterName: citizen.fullName,
            reporterPhone: citizen.phoneNumber ?? '',
            category: 'Fire',
            description: 'Resolved warehouse smoke incident.',
            latitude: 10.7250,
            longitude: 122.5580,
            barangay: 'Jaro - Plaza Rizal',
            status: AppConstants.statusResolved,
            priority: AppConstants.priorityHigh,
            assignedAgency: 'Bureau of Fire Protection (BFP Iloilo)',
            resolutionNotes: 'Fire suppressed and inspected.',
            createdAt: DateTime(2026, 12, 6, 14, 10),
            updatedAt: DateTime(2026, 12, 6, 14, 30),
          ),
          IncidentModel(
            id: 'INC-RES-MORE',
            reporterId: citizen.uid,
            reporterName: citizen.fullName,
            reporterPhone: citizen.phoneNumber ?? '',
            category: 'Hazard',
            description: 'Resolved downed electrical wire.',
            latitude: 10.7250,
            longitude: 122.5580,
            barangay: 'Molo - Boulevard',
            status: AppConstants.statusResolved,
            priority: AppConstants.priorityStandard,
            assignedAgency: 'MORE Electric Power Corp (Technical)',
            resolutionNotes: 'Line de-energized and repaired.',
            createdAt: DateTime(2026, 12, 6, 15, 0),
            updatedAt: DateTime(2026, 12, 6, 15, 45),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Column(
                  children: [
                    for (final inc in resolvedIncidents) ...[
                      ResolvedIncidentCard(incident: inc, onTap: () {}),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Bureau of Fire Protection (BFP Iloilo)'),
          findsOneWidget,
        );
        expect(
          find.text('MORE Electric Power Corp (Technical)'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(430, 932);
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final authProvider = AuthProvider(authService);
        final repo = _FakeCitizenIncidentRepository(resolvedIncidents);
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        )..setAuthenticatedUser(citizen);
        final advisoryProvider = AdvisoryProvider(AdvisoryService());
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(repo.dispose);
        addTearDown(advisoryProvider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
              ChangeNotifierProvider<AdvisoryProvider>.value(
                value: advisoryProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HomeScreen(initialNavIndex: 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Your Resolved Reports'), findsOneWidget);
        expect(find.text('Public Resolved Feed'), findsNothing);
        expect(
          find.text('Bureau of Fire Protection (BFP Iloilo)'),
          findsOneWidget,
        );
        expect(
          find.text('MORE Electric Power Corp (Technical)'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Activity tab shows Rejected filter pill when rejected incidents exist and filters exclusively to rejected items',
      (tester) async {
        final incidents = <IncidentModel>[
          _buildCitizenIncident(
            id: 'INC-ACT-9',
            status: AppConstants.statusPending,
            description: 'Pending active incident.',
          ),
          _buildCitizenIncident(
            id: 'INC-RES-9',
            status: AppConstants.statusResolved,
            description: 'Resolved incident.',
          ),
          _buildCitizenIncident(
            id: 'INC-REJ-9',
            status: AppConstants.statusRejected,
            description: 'Rejected duplicate incident.',
            resolutionNotes: 'Duplicate submission.',
          ),
        ];

        await _pumpCitizenActivityTab(tester, incidents: incidents);

        final rejectedFilter = find.text('Rejected (1)');
        expect(rejectedFilter, findsOneWidget);
        await tester.ensureVisible(rejectedFilter);
        await tester.pumpAndSettle();
        await tester.tap(rejectedFilter);
        await tester.pumpAndSettle();

        expect(find.text('Rejected duplicate incident.'), findsOneWidget);
        expect(find.text('Pending active incident.'), findsNothing);
        expect(find.text('Resolved incident.'), findsNothing);
      },
    );

    test('HomeScreen.formatRelativeTime never produces negative durations', () {
      final now = DateTime(2026, 12, 7, 14, 0, 0);
      expect(
        HomeScreen.formatRelativeTime(
          now.add(const Duration(minutes: 2)),
          now: now,
        ),
        'Just now',
      );
      expect(
        HomeScreen.formatRelativeTime(
          now.subtract(const Duration(seconds: 30)),
          now: now,
        ),
        'Just now',
      );
      expect(
        HomeScreen.formatRelativeTime(
          now.subtract(const Duration(minutes: 5)),
          now: now,
        ),
        '5 mins ago',
      );
      expect(
        HomeScreen.formatRelativeTime(
          now.subtract(const Duration(hours: 3)),
          now: now,
        ),
        '3 hrs ago',
      );
      expect(
        HomeScreen.formatRelativeTime(
          now.subtract(const Duration(days: 2)),
          now: now,
        ),
        '2 days ago',
      );
    });

    testWidgets(
      'HomeScreen direct role guard redirects agency accounts to AgencyDashboard',
      (tester) async {
        final agencyUser = UserModel(
          uid: 'agency-guard-1',
          email: 'ops@agency.test',
          fullName: 'Agency Ops',
          role: 'agency',
          department: null,
          isActive: true,
          createdAt: DateTime(2026, 12, 1),
        );
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(agencyUser);
        final authProvider = AuthProvider(authService);
        final incidentProvider = IncidentProvider(IncidentService());
        final advisoryProvider = AdvisoryProvider(AdvisoryService());
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(advisoryProvider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
              ChangeNotifierProvider<AdvisoryProvider>.value(
                value: advisoryProvider,
              ),
            ],
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AgencyDashboard), findsOneWidget);
      },
    );
  });

  group('UI-01B Citizen Home News, Weather & Search Cleanup', () {
    testWidgets(
      'HomeScreen renders without AdvisoryProvider and omits fabricated news, weather, PAGASA, river telemetry, and search',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = _citizenUser();
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final authProvider = AuthProvider(authService);
        final repo = _FakeCitizenIncidentRepository(const <IncidentModel>[]);
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        )..setAuthenticatedUser(citizen);
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(repo.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HomeScreen(initialNavIndex: 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Latest in', findRichText: true), findsNothing);
        expect(find.textContaining('October 20, 2026', findRichText: true), findsNothing);
        expect(find.textContaining('October 18, 2026', findRichText: true), findsNothing);
        expect(find.textContaining('Typhoon Gale', findRichText: true), findsNothing);
        expect(find.textContaining('Iloilo River', findRichText: true), findsNothing);
        expect(find.textContaining('Mandurriao Diversion Road', findRichText: true), findsNothing);
        expect(find.textContaining('WEATHER & TELEMETRY', findRichText: true), findsNothing);
        expect(find.textContaining('TCWS Signal #1', findRichText: true), findsNothing);
        expect(find.textContaining('PAGASA', findRichText: true), findsNothing);
        expect(find.textContaining('What would you like to do today?', findRichText: true), findsNothing);
        expect(find.text('See All'), findsNothing);
        expect(find.byType(TextField), findsNothing);

        expect(find.text('Report an Issue'), findsOneWidget);
        expect(find.text('Your Resolved Reports'), findsOneWidget);
        expect(find.bySemanticsLabel('Open report notifications'), findsOneWidget);
        expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
        expect(find.text('Home'), findsOneWidget);
        expect(find.text('Activity'), findsOneWidget);
        expect(find.text('Emergency'), findsOneWidget);
        expect(find.text('Account'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'full HomeScreen Tab 0 renders at 360x800 without layout exceptions',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = _citizenUser();
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final authProvider = AuthProvider(authService);
        final repo = _FakeCitizenIncidentRepository([
          _buildCitizenIncident(
            id: 'INC-RES-360',
            status: AppConstants.statusResolved,
            description: 'Resolved neighborhood hazard.',
            resolutionNotes: 'Cleared by response team.',
          ),
        ]);
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        )..setAuthenticatedUser(citizen);
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(repo.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HomeScreen(initialNavIndex: 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Report an Issue'), findsOneWidget);
        expect(find.text('Your Resolved Reports'), findsOneWidget);
        expect(find.byType(ResolvedIncidentCard), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'signed-out citizen can open Emergency tab without AdvisoryProvider and see Call 911 and Iloilo hotlines',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final authProvider = AuthProvider(AuthService(useDemoSession: false));
        final repo = _FakeCitizenIncidentRepository(const <IncidentModel>[]);
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        );
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(repo.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HomeScreen(initialNavIndex: 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Report an Issue'), findsOneWidget);
        expect(find.byKey(const Key('home-signed-out-reports-card')), findsOneWidget);
        expect(find.byType(TextField), findsNothing);

        await tester.tap(find.text('Emergency'));
        await tester.pumpAndSettle();

        expect(find.byType(EmergencyResourcesScreen), findsOneWidget);
        expect(find.text('Call 911'), findsOneWidget);
        for (final hotline in AppConstants.hotlines) {
          expect(find.text(hotline['agency']!), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  });
}
