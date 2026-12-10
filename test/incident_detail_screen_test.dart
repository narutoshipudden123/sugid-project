import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/config/theme.dart';
import 'package:sugid/models/incident_model.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/screens/citizen/incident_detail_screen.dart';
import 'package:sugid/services/incident_service.dart';

double _relativeLuminance(Color color) {
  double linearize(double channel) => channel <= 0.03928
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();

  final r = linearize(color.r);
  final g = linearize(color.g);
  final b = linearize(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrastRatio(Color foreground, Color background) {
  final l1 = _relativeLuminance(foreground);
  final l2 = _relativeLuminance(background);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

IncidentModel _buildIncident({
  required String status,
  String? resolutionNotes,
  String? assignedAgency = 'Bureau of Fire Protection (BFP Iloilo)',
  String? assignedResponderId = 'BFP-TRUCK-02',
}) => IncidentModel(
  id: 'INC-CIT-501',
  reporterId: 'cit-001',
  reporterName: 'Maria Santos',
  reporterPhone: '+639171234567',
  category: 'Fire',
  description: 'Heavy smoke visible from warehouse roof near Jaro Plaza.',
  photoUrl: null,
  latitude: 10.7250,
  longitude: 122.5580,
  locationIsKnown: true,
  address: 'Lopez Jaena St., Jaro',
  barangay: 'Jaro - Plaza Rizal',
  city: AppConstants.targetCity,
  status: status,
  priority: AppConstants.priorityHigh,
  assignedAgency: assignedAgency,
  assignedResponderId: assignedResponderId,
  resolutionNotes: resolutionNotes,
  statusHistory: <StatusHistoryItem>[
    StatusHistoryItem(
      status: AppConstants.statusPending,
      changedById: 'cit-001',
      changedByName: 'Maria Santos',
      timestamp: DateTime(2026, 12, 6, 14, 10),
      note: 'Incident report submitted.',
    ),
    if (status != AppConstants.statusPending)
      StatusHistoryItem(
        status: status,
        changedById: 'staff-001',
        changedByName: 'CDRRMO Staff',
        timestamp: DateTime(2026, 12, 6, 14, 20),
        note: 'Transitioned to $status.',
      ),
  ],
  createdAt: DateTime(2026, 12, 6, 14, 10),
  updatedAt: DateTime(2026, 12, 6, 14, 20),
);

Future<void> _pumpIncidentDetail(
  WidgetTester tester, {
  required IncidentModel incident,
  Size surfaceSize = const Size(1024, 900),
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final provider = IncidentProvider(IncidentService())
    ..selectIncident(incident);
  addTearDown(provider.dispose);

  await tester.pumpWidget(
    ChangeNotifierProvider<IncidentProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const IncidentDetailScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('IncidentDetailScreen P1.2-A lifecycle stepper and notes', () {
    const operationalStatuses = <String>[
      AppConstants.statusPending,
      AppConstants.statusVerified,
      AppConstants.statusDispatched,
      AppConstants.statusAcknowledged,
      AppConstants.statusInProgress,
      AppConstants.statusResolved,
    ];

    for (var idx = 0; idx < operationalStatuses.length; idx++) {
      final status = operationalStatuses[idx];
      testWidgets(
        'renders 6-step lifecycle accurately with AA contrast for $status',
        (tester) async {
          await _pumpIncidentDetail(
            tester,
            incident: _buildIncident(status: status),
          );

          expect(
            find.byKey(const Key('incident-lifecycle-stepper')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('incident-rejected-banner')),
            findsNothing,
          );

          expect(
            find.byKey(const Key('lifecycle-step-label-Pending')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('lifecycle-step-label-Verified')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('lifecycle-step-label-Dispatched')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('lifecycle-step-label-Acknowledged')),
            findsOneWidget,
          );
          final inProgressLabel = tester.widget<Text>(
            find.byKey(const Key('lifecycle-step-label-InProgress')),
          );
          expect(inProgressLabel.data, 'In Progress');
          expect(
            find.byKey(const Key('lifecycle-step-label-Resolved')),
            findsOneWidget,
          );

          final activeLabel = tester.widget<Text>(
            find.byKey(Key('lifecycle-step-label-$status')),
          );
          final labelColor = activeLabel.style?.color;
          expect(labelColor, isNotNull);
          expect(labelColor, isNot(Colors.white));
          expect(
            _contrastRatio(labelColor!, AppTheme.surfaceElevated),
            greaterThanOrEqualTo(4.5),
          );

          for (var prior = 0; prior < idx; prior++) {
            final priorStep = find.byKey(
              Key('lifecycle-step-${operationalStatuses[prior]}'),
            );
            expect(
              find.descendant(of: priorStep, matching: find.byIcon(Icons.check)),
              findsOneWidget,
            );
          }

          final currentStepFinder = find.byKey(Key('lifecycle-step-$status'));
          if (status == AppConstants.statusResolved) {
            expect(
              find.byKey(const Key('incident-resolved-terminal-banner')),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: currentStepFinder,
                matching: find.byIcon(Icons.check),
              ),
              findsOneWidget,
            );
            expect(labelColor, AppTheme.successGreen);
          } else {
            expect(
              find.byKey(const Key('incident-resolved-terminal-banner')),
              findsNothing,
            );
            expect(
              find.descendant(
                of: currentStepFinder,
                matching: find.text('${idx + 1}'),
              ),
              findsOneWidget,
            );
            expect(labelColor, AppTheme.primary);
          }
        },
      );
    }

    testWidgets(
      'displays terminal rejection banner and Rejection Reason card for Rejected incidents',
      (tester) async {
        await _pumpIncidentDetail(
          tester,
          incident: _buildIncident(
            status: AppConstants.statusRejected,
            assignedAgency: null,
            assignedResponderId: null,
            resolutionNotes: 'Confirmed prank report with unverified photo.',
          ),
        );

        expect(find.byKey(const Key('incident-lifecycle-stepper')), findsNothing);
        expect(
          find.byKey(const Key('incident-rejected-banner')),
          findsOneWidget,
        );
        expect(find.text('Report Rejected'), findsOneWidget);
        expect(find.byIcon(Icons.cancel_rounded), findsWidgets);

        expect(
          find.byKey(const Key('incident-rejection-reason-card')),
          findsOneWidget,
        );
        expect(find.text('Rejection Reason'), findsOneWidget);
        expect(
          find.text('Confirmed prank report with unverified photo.'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('incident-resolution-notes-card')),
          findsNothing,
        );
        expect(find.text('Official Resolution Notes'), findsNothing);
      },
    );

    testWidgets(
      'preserves Official Resolution Notes card for Resolved incidents and handles empty notes safely',
      (tester) async {
        await _pumpIncidentDetail(
          tester,
          incident: _buildIncident(
            status: AppConstants.statusResolved,
            resolutionNotes: 'Fire extinguished and scene declared safe.',
          ),
        );

        expect(
          find.byKey(const Key('incident-resolution-notes-card')),
          findsOneWidget,
        );
        expect(find.text('Official Resolution Notes'), findsOneWidget);
        expect(
          find.text('Fire extinguished and scene declared safe.'),
          findsOneWidget,
        );
        expect(find.text('Rejection Reason'), findsNothing);

        await _pumpIncidentDetail(
          tester,
          incident: _buildIncident(
            status: AppConstants.statusRejected,
            assignedAgency: null,
            resolutionNotes: '   ',
          ),
        );
        expect(
          find.byKey(const Key('incident-rejection-reason-card')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('incident-resolution-notes-card')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'renders cleanly on 390x844 mobile viewport without layout overflow for operational and rejected states',
      (tester) async {
        await _pumpIncidentDetail(
          tester,
          incident: _buildIncident(status: AppConstants.statusAcknowledged),
          surfaceSize: const Size(390, 844),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('incident-lifecycle-stepper')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('lifecycle-step-label-Acknowledged')),
          findsOneWidget,
        );

        await _pumpIncidentDetail(
          tester,
          incident: _buildIncident(
            status: AppConstants.statusRejected,
            assignedAgency: null,
            resolutionNotes: 'Duplicate report already closed.',
          ),
          surfaceSize: const Size(390, 844),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('incident-rejected-banner')),
          findsOneWidget,
        );
        expect(find.text('Rejection Reason'), findsOneWidget);
      },
    );
  });
}
