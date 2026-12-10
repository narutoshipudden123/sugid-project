import 'dart:async';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/config/theme.dart';
import 'package:sugid/models/incident_model.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/screens/report/report_screen.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/draft_photo_lifecycle.dart';
import 'package:sugid/services/firebase_incident_repository.dart';
import 'package:sugid/services/firebase_storage_service.dart';
import 'package:sugid/services/incident_service.dart';

class _SubmittedPayload {
  const _SubmittedPayload({
    required this.incidentId,
    required this.category,
    required this.description,
    required this.barangay,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.photoUrl,
  });

  final String? incidentId;
  final String category;
  final String description;
  final String barangay;
  final String address;
  final double latitude;
  final double longitude;
  final String? photoUrl;
}

class _FakeReportIncidentRepository extends Fake
    implements FirebaseIncidentRepository {
  _FakeReportIncidentRepository({this.submitError, this.pendingCompleter});

  final Object? submitError;
  final Completer<void>? pendingCompleter;
  final List<_SubmittedPayload> submissions = <_SubmittedPayload>[];
  final StreamController<List<IncidentModel>> _controller =
      StreamController<List<IncidentModel>>.broadcast();

  @override
  bool isSignedInAs(UserModel user) => true;

  @override
  Stream<List<IncidentModel>> watchIncidents(UserModel user) =>
      _controller.stream;

  @override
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
    submissions.add(
      _SubmittedPayload(
        incidentId: incidentId,
        category: category,
        description: description,
        barangay: barangay,
        address: address,
        latitude: latitude,
        longitude: longitude,
        photoUrl: photoUrl,
      ),
    );
    if (pendingCompleter != null) {
      await pendingCompleter!.future;
    }
    if (submitError != null) {
      throw submitError!;
    }
    return IncidentModel(
      id: incidentId ?? 'INC-CREATED-001',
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
      priority: IncidentModel.calculatePriority(category, isSevere: isSevere),
      createdAt: incidentTime,
      updatedAt: incidentTime,
    );
  }

  Future<void> dispose() => _controller.close();
}

class _FakeStorageRef extends Fake implements Reference {
  _FakeStorageRef(this._fullPath, this._deletedPaths);

  final String _fullPath;
  final List<String> _deletedPaths;

  @override
  String get fullPath => _fullPath;

  @override
  Reference child(String path) {
    final normalized = _fullPath.isEmpty ? path : '$_fullPath/$path';
    return _FakeStorageRef(normalized, _deletedPaths);
  }

  @override
  Future<void> delete() async {
    _deletedPaths.add(_fullPath);
  }
}

class _FakeFirebaseStorage extends Fake implements FirebaseStorage {
  final List<String> deletedPaths = <String>[];

  @override
  Reference ref([String? path]) => _FakeStorageRef(path ?? '', deletedPaths);
}

UserModel _citizenUser() => UserModel(
  uid: 'cit-review-001',
  email: 'citizen@auth.sugid.ph',
  fullName: 'Maria Santos',
  phoneNumber: '+639171234567',
  role: 'citizen',
  barangay: 'Jaro - Plaza Rizal',
  isActive: true,
  createdAt: DateTime(2026, 12, 1),
);

class _ReportHarness {
  _ReportHarness({
    required this.repository,
    required this.storage,
    required this.lifecycle,
    required this.deletedByLifecycle,
    required this.uploadCalls,
  });

  final _FakeReportIncidentRepository repository;
  final _FakeFirebaseStorage storage;
  final DraftPhotoLifecycle lifecycle;
  final List<String> deletedByLifecycle;
  final ValueNotifier<int> uploadCalls;
}

Future<_ReportHarness> _pumpReportScreen(
  WidgetTester tester, {
  Object? submitError,
  Completer<void>? pendingCompleter,
  Size surfaceSize = const Size(390, 844),
  String draftIncidentId = 'inc-draft-review-01',
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final citizen = _citizenUser();
  final authService = AuthService(useDemoSession: false)
    ..setCurrentUser(citizen);
  final authProvider = AuthProvider(authService);
  final repository = _FakeReportIncidentRepository(
    submitError: submitError,
    pendingCompleter: pendingCompleter,
  );
  final fakeStorage = _FakeFirebaseStorage();
  final storageService = FirebaseStorageService.forTesting(fakeStorage);
  final incidentProvider = IncidentProvider(
    IncidentService(),
    firebaseRepository: repository,
    storageService: storageService,
  )..setAuthenticatedUser(citizen);

  final deletedByLifecycle = <String>[];
  final lifecycle = DraftPhotoLifecycle(
    deletePhoto: (path) async => deletedByLifecycle.add(path),
  );
  final uploadCalls = ValueNotifier<int>(0);

  addTearDown(incidentProvider.dispose);
  addTearDown(repository.dispose);
  addTearDown(uploadCalls.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
        ChangeNotifierProvider<IncidentProvider>.value(value: incidentProvider),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        routes: {
          '/citizen': (_) => const Scaffold(body: Text('Citizen Dashboard')),
        },
        home: ReportScreen(
          draftPhotoLifecycle: lifecycle,
          mapPickerBuilder:
              ({
                required initialLat,
                required initialLng,
                required initialBarangay,
                required onLocationChanged,
                required onAddressSelected,
              }) => Container(
                key: const Key('test-map-picker'),
                padding: const EdgeInsets.all(12),
                color: const Color(0xFFE2E8F0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ElevatedButton(
                      key: const Key('pick-jaro-location'),
                      onPressed: () {
                        onLocationChanged(
                          10.72500,
                          122.55800,
                          'Jaro - Plaza Rizal',
                        );
                        onAddressSelected('Lopez Jaena St., Jaro');
                      },
                      child: const Text('Pick Jaro Location'),
                    ),
                    const SizedBox(height: 6),
                    ElevatedButton(
                      key: const Key('pick-molo-location'),
                      onPressed: () {
                        onLocationChanged(
                          10.69550,
                          122.54120,
                          'Molo - Plaza',
                        );
                        onAddressSelected('Molo Boulevard');
                      },
                      child: const Text('Pick Molo Location'),
                    ),
                  ],
                ),
              ),
          photoUploader:
              ({required existingDraftIncidentId, required reporterUid}) async {
                uploadCalls.value += 1;
                final id = existingDraftIncidentId ?? draftIncidentId;
                final path =
                    'incident_photos/$id/${reporterUid}_photo_${uploadCalls.value}.jpg';
                return ReportPhotoUploadResult(
                  incidentId: id,
                  downloadUrl: 'https://storage.example.com/$path',
                  storagePath: path,
                  fileName: 'scene_${uploadCalls.value}.jpg',
                  sizeMb: 1.25,
                );
              },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  return _ReportHarness(
    repository: repository,
    storage: fakeStorage,
    lifecycle: lifecycle,
    deletedByLifecycle: deletedByLifecycle,
    uploadCalls: uploadCalls,
  );
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _fillValidReportForm(
  WidgetTester tester, {
  String categoryLabel = 'Fire',
  String description =
      'Thick smoke and flames seen on the second floor near Jaro Plaza.',
  bool pickLocation = true,
  bool attachPhoto = true,
}) async {
  await _tapVisible(tester, find.text(categoryLabel));

  if (pickLocation) {
    await _tapVisible(tester, find.byKey(const Key('pick-jaro-location')));
  }

  final descriptionField = find.byType(TextFormField).at(1);
  await tester.ensureVisible(descriptionField);
  await tester.pumpAndSettle();
  await tester.enterText(descriptionField, description);
  await tester.pumpAndSettle();

  if (attachPhoto) {
    await _tapVisible(tester, find.text('Add a photo of the scene'));
    await _tapVisible(tester, find.text('Choose File from Device'));
  }
}

void main() {
  group('ReportScreen P1.2-B in-place Review stage', () {
    testWidgets(
      'displays Review stage after form completion with accurate incident type, description, photo, and location without overflow on 390x844 mobile',
      (tester) async {
        const expectedDescription =
            'Thick smoke and flames seen on the second floor near Jaro Plaza.';
        final harness = await _pumpReportScreen(
          tester,
          surfaceSize: const Size(390, 844),
        );

        expect(find.byKey(const Key('report-review-stage')), findsNothing);

        await _fillValidReportForm(
          tester,
          description: expectedDescription,
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('report-review-stage')), findsOneWidget);
        expect(find.text('Review Report'), findsWidgets);

        expect(
          tester
              .widget<Text>(find.byKey(const Key('review-incident-type')))
              .data,
          'Fire',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('review-incident-description')),
              )
              .data,
          expectedDescription,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('review-location-address')))
              .data,
          'Lopez Jaena St., Jaro',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('review-location-barangay')))
              .data,
          'Jaro - Plaza Rizal',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('review-location-coordinates')),
              )
              .data,
          '10.72500° N, 122.55800° E',
        );

        final previewImage = tester.widget<Image>(
          find.byKey(const Key('review-photo-preview')),
        );
        expect(previewImage.image, isA<NetworkImage>());
        expect(
          (previewImage.image as NetworkImage).url,
          'https://storage.example.com/incident_photos/inc-draft-review-01/cit-review-001_photo_1.jpg',
        );

        expect(harness.repository.submissions, isEmpty);
      },
    );

    testWidgets(
      'preserves form state, ReportScreen instance, draft photo lifecycle, and single upload across Back to Edit and returning to Review',
      (tester) async {
        final harness = await _pumpReportScreen(tester);
        final initialState = tester.state(find.byType(ReportScreen));

        await _fillValidReportForm(tester);
        expect(harness.uploadCalls.value, 1);

        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );
        expect(find.byKey(const Key('report-review-stage')), findsOneWidget);

        await _tapVisible(
          tester,
          find.byKey(const Key('report-back-to-edit-button')),
        );
        expect(find.byKey(const Key('report-review-stage')), findsNothing);
        expect(identical(tester.state(find.byType(ReportScreen)), initialState), isTrue);
        expect(harness.lifecycle.isDisposed, isFalse);
        expect(harness.lifecycle.state, DraftPhotoState.draft);
        expect(harness.deletedByLifecycle, isEmpty);
        expect(harness.uploadCalls.value, 1);

        final descriptionField = find.byType(TextFormField).at(1);
        final updatedDescription =
            'Updated: Fire spreading toward adjacent warehouse in Jaro Plaza.';
        await tester.ensureVisible(descriptionField);
        await tester.pumpAndSettle();
        await tester.enterText(descriptionField, updatedDescription);
        await tester.pumpAndSettle();
        await _tapVisible(tester, find.text('Flood'));

        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('review-incident-type')))
              .data,
          'Flood',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('review-incident-description')),
              )
              .data,
          updatedDescription,
        );
        expect(find.byKey(const Key('review-photo-preview')), findsOneWidget);
        expect(harness.uploadCalls.value, 1);
        expect(harness.deletedByLifecycle, isEmpty);

        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('report-review-stage')), findsNothing);
        expect(harness.lifecycle.isDisposed, isFalse);
        expect(harness.deletedByLifecycle, isEmpty);
      },
    );

    testWidgets(
      'prevents progression to Review when required fields (category, location, description, photo) are missing',
      (tester) async {
        final harness = await _pumpReportScreen(tester);

        await _tapVisible(tester, find.text('Fire'));
        await _tapVisible(tester, find.byKey(const Key('pick-jaro-location')));
        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );
        expect(find.byKey(const Key('report-review-stage')), findsNothing);
        expect(
          find.text('Add a short description (at least 10 characters).'),
          findsOneWidget,
        );

        final descriptionField = find.byType(TextFormField).at(1);
        await tester.ensureVisible(descriptionField);
        await tester.pumpAndSettle();
        await tester.enterText(
          descriptionField,
          'Valid emergency description with more than ten characters.',
        );
        await tester.pumpAndSettle();
        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );
        expect(find.byKey(const Key('report-review-stage')), findsNothing);
        expect(
          find.text('Photo evidence is required before submitting an incident.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Understood'));
        await tester.pumpAndSettle();

        expect(harness.repository.submissions, isEmpty);
      },
    );

    testWidgets(
      'prevents progression to Review when location has not been selected',
      (tester) async {
        final harness = await _pumpReportScreen(tester);

        await _fillValidReportForm(tester, pickLocation: false);
        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );

        expect(find.byKey(const Key('report-review-stage')), findsNothing);
        expect(harness.repository.submissions, isEmpty);
      },
    );

    testWidgets(
      'final Submit executes existing submission workflow with preserved draft incident ID and prevents duplicate submissions while in flight',
      (tester) async {
        final completer = Completer<void>();
        addTearDown(() {
          if (!completer.isCompleted) completer.complete();
        });
        final harness = await _pumpReportScreen(
          tester,
          pendingCompleter: completer,
          draftIncidentId: 'inc-draft-submit-99',
        );

        await _fillValidReportForm(tester);
        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );

        final submitFinder = find.byKey(
          const Key('report-final-submit-button'),
        );
        await tester.ensureVisible(submitFinder);
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(harness.repository.submissions, hasLength(1));
        expect(find.text('Waiting for confirmation'), findsOneWidget);
        expect(tester.widget<ElevatedButton>(submitFinder).onPressed, isNull);

        await tester.tap(submitFinder, warnIfMissed: false);
        await tester.pump();
        expect(harness.repository.submissions, hasLength(1));

        completer.complete();
        await tester.pumpAndSettle();

        final submitted = harness.repository.submissions.single;
        expect(submitted.incidentId, 'inc-draft-submit-99');
        expect(submitted.category, 'Fire');
        expect(submitted.barangay, 'Jaro - Plaza Rizal');
        expect(submitted.address, 'Lopez Jaena St., Jaro');
        expect(
          submitted.photoUrl,
          'https://storage.example.com/incident_photos/inc-draft-submit-99/cit-review-001_photo_1.jpg',
        );
        expect(harness.lifecycle.state, DraftPhotoState.committed);
        expect(harness.deletedByLifecycle, isEmpty);
        expect(harness.storage.deletedPaths, isEmpty);
        expect(find.text('Report submitted'), findsOneWidget);
        expect(
          find.text('Incident Reference: #inc-draft-submit-99'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'preserves confirmed-failure photo cleanup and returns to Edit when draft photo is removed after server rejection',
      (tester) async {
        final harness = await _pumpReportScreen(
          tester,
          draftIncidentId: 'inc-draft-denied-01',
          submitError: FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message: 'Rule rejected',
          ),
        );

        await _fillValidReportForm(tester);
        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('report-final-submit-button')),
        );

        const expectedPath =
            'incident_photos/inc-draft-denied-01/cit-review-001_photo_1.jpg';
        expect(harness.storage.deletedPaths, <String>[expectedPath]);
        expect(harness.deletedByLifecycle, isEmpty);
        expect(harness.lifecycle.state, DraftPhotoState.empty);
        expect(find.byKey(const Key('report-review-stage')), findsNothing);
      },
    );

    testWidgets(
      'preserves photo on uncertain submission failure and cleans up unsubmitted draft only on screen disposal',
      (tester) async {
        final uncertainHarness = await _pumpReportScreen(
          tester,
          draftIncidentId: 'inc-draft-uncertain-01',
          submitError: FirebaseException(
            plugin: 'cloud_firestore',
            code: 'unavailable',
            message: 'Network timeout',
          ),
        );

        await _fillValidReportForm(tester);
        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('report-final-submit-button')),
        );

        expect(uncertainHarness.storage.deletedPaths, isEmpty);
        expect(uncertainHarness.deletedByLifecycle, isEmpty);
        expect(uncertainHarness.lifecycle.state, DraftPhotoState.uncertain);
        expect(find.byKey(const Key('report-review-stage')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(uncertainHarness.deletedByLifecycle, isEmpty);

        final abandonedHarness = await _pumpReportScreen(
          tester,
          draftIncidentId: 'inc-draft-abandoned-01',
        );
        await _fillValidReportForm(tester);
        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );
        expect(abandonedHarness.deletedByLifecycle, isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(abandonedHarness.deletedByLifecycle, <String>[
          'incident_photos/inc-draft-abandoned-01/cit-review-001_photo_1.jpg',
        ]);
      },
    );

    testWidgets(
      'UI-01A Back to Dashboard pops back to existing dashboard without stacking a duplicate /citizen route',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = _citizenUser();
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final authProvider = AuthProvider(authService);
        final repository = _FakeReportIncidentRepository();
        final fakeStorage = _FakeFirebaseStorage();
        final storageService = FirebaseStorageService.forTesting(fakeStorage);
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repository,
          storageService: storageService,
        )..setAuthenticatedUser(citizen);
        final lifecycle = DraftPhotoLifecycle(deletePhoto: (_) async {});
        var duplicateCitizenRouteBuilt = 0;

        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(repository.dispose);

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
              routes: {
                '/citizen': (_) {
                  duplicateCitizenRouteBuilt++;
                  return const Scaffold(body: Text('Duplicate Citizen Route'));
                },
              },
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ReportScreen(
                          draftPhotoLifecycle: lifecycle,
                          mapPickerBuilder:
                              ({
                                required initialLat,
                                required initialLng,
                                required initialBarangay,
                                required onLocationChanged,
                                required onAddressSelected,
                              }) => ElevatedButton(
                                key: const Key('pick-jaro-location'),
                                onPressed: () {
                                  onLocationChanged(
                                    10.72500,
                                    122.55800,
                                    'Jaro - Plaza Rizal',
                                  );
                                  onAddressSelected('Lopez Jaena St., Jaro');
                                },
                                child: const Text('Pick Jaro Location'),
                              ),
                          photoUploader:
                              ({
                                required existingDraftIncidentId,
                                required reporterUid,
                              }) async {
                                const id = 'inc-nav-pop-01';
                                const path =
                                    'incident_photos/$id/cit-review-001_photo_1.jpg';
                                return const ReportPhotoUploadResult(
                                  incidentId: id,
                                  downloadUrl:
                                      'https://storage.example.com/$path',
                                  storagePath: path,
                                  fileName: 'scene_1.jpg',
                                  sizeMb: 1.0,
                                );
                              },
                        ),
                      ),
                    ),
                    child: const Text('Existing Citizen Dashboard'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Existing Citizen Dashboard'));
        await tester.pumpAndSettle();

        await _fillValidReportForm(tester);
        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('report-final-submit-button')),
        );

        expect(find.text('Back to Dashboard'), findsOneWidget);
        await tester.tap(find.text('Back to Dashboard'));
        await tester.pumpAndSettle();

        expect(find.text('Existing Citizen Dashboard'), findsOneWidget);
        expect(duplicateCitizenRouteBuilt, 0);
        final nav = tester.state<NavigatorState>(find.byType(Navigator));
        expect(nav.canPop(), isFalse);
      },
    );

    testWidgets(
      'exposes all 4 approved incident categories and blocks Review stage until required fields are completed',
      (tester) async {
        await _pumpReportScreen(tester);

        for (final category in AppConstants.categories) {
          expect(find.text(category), findsWidgets);
        }

        await _tapVisible(
          tester,
          find.byKey(const Key('report-continue-review-button')),
        );

        expect(find.byKey(const Key('report-review-stage')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
