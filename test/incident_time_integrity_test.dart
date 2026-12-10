import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:firebase_storage/firebase_storage.dart';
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
import 'package:sugid/screens/citizen/incident_detail_screen.dart';
import 'package:sugid/screens/dispatcher/dispatcher_dashboard.dart';
import 'package:sugid/screens/home/home_screen.dart';
import 'package:sugid/screens/report/report_screen.dart';
import 'package:sugid/services/advisory_service.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/draft_photo_lifecycle.dart';
import 'package:sugid/services/firebase_incident_repository.dart';
import 'package:sugid/services/firebase_storage_service.dart';
import 'package:sugid/services/firebase_units_repository.dart';
import 'package:sugid/services/incident_service.dart';

class _FakeAuthUser extends Fake implements User {
  _FakeAuthUser(this._uid);
  final String _uid;
  @override
  String get uid => _uid;
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  _FakeFirebaseAuth(this.currentUser);
  @override
  User? currentUser;
}

class _FakeSnapshotMetadata extends Fake implements SnapshotMetadata {
  _FakeSnapshotMetadata({required this.hasPendingWrites});
  @override
  final bool hasPendingWrites;
}

// ignore: subtype_of_sealed_class
class _FakeDocumentSnapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDocumentSnapshot({
    required this.id,
    required this.exists,
    Map<String, dynamic>? data,
  }) : _data = data == null ? null : Map<String, dynamic>.from(data),
       metadata = _FakeSnapshotMetadata(hasPendingWrites: false);

  @override
  final String id;
  @override
  final bool exists;
  final Map<String, dynamic>? _data;
  @override
  final SnapshotMetadata metadata;

  @override
  Map<String, dynamic>? data() =>
      _data == null ? null : Map<String, dynamic>.from(_data);
}

class _InMemoryIncidentsStore {
  final Map<String, Map<String, dynamic>> docs = <String, Map<String, dynamic>>{};
  final List<String> operations = <String>[];
  Map<String, dynamic>? lastSetPayload;
  String? currentUid;
  Object? nextSetError;

  Future<void> handleSet(String docId, Map<String, dynamic> data) async {
    operations.add('set:$docId');
    lastSetPayload = Map<String, dynamic>.from(data);
    final forced = nextSetError;
    if (forced != null) {
      nextSetError = null;
      throw forced;
    }
    if (docs.containsKey(docId)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Citizens cannot overwrite existing incident.',
      );
    }
    final stored = Map<String, dynamic>.from(data);
    final serverNow = Timestamp.now();
    if (stored['createdAt'] is FieldValue) stored['createdAt'] = serverNow;
    if (stored['updatedAt'] is FieldValue) stored['updatedAt'] = serverNow;
    docs[docId] = stored;
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> handleGet(
    String docId,
    GetOptions? options,
  ) async {
    final tag = options?.source == Source.server ? 'server' : 'default';
    operations.add('get($tag):$docId');
    final existing = docs[docId];
    if (existing == null || existing['reporterId'] != currentUid) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Denied',
      );
    }
    return _FakeDocumentSnapshot(id: docId, exists: true, data: existing);
  }
}

// ignore: subtype_of_sealed_class
class _FakeDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(this.id, this._store);
  @override
  final String id;
  final _InMemoryIncidentsStore _store;

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) =>
      _store.handleSet(id, data);

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      _store.handleGet(id, options);
}

// ignore: subtype_of_sealed_class
class _FakeIncidentsCollection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _FakeIncidentsCollection(this._store);
  final _InMemoryIncidentsStore _store;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _FakeDocRef(path ?? 'auto-inc-time-1', _store);

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) => this;

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => const Stream<QuerySnapshot<Map<String, dynamic>>>.empty();
}

class _FakeFirestore extends Fake implements FirebaseFirestore {
  _FakeFirestore(this._store);
  final _InMemoryIncidentsStore _store;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _FakeIncidentsCollection(_store);
}

class _FakeStorageRef extends Fake implements Reference {
  _FakeStorageRef(this._fullPath, this._deletedPaths);
  final String _fullPath;
  final List<String> _deletedPaths;
  @override
  String get fullPath => _fullPath;
  @override
  Reference child(String path) => _FakeStorageRef(
    _fullPath.isEmpty ? path : '$_fullPath/$path',
    _deletedPaths,
  );
  @override
  Future<void> delete() async => _deletedPaths.add(_fullPath);
}

class _FakeStorage extends Fake implements FirebaseStorage {
  final List<String> deletedPaths = <String>[];
  @override
  Reference ref([String? path]) => _FakeStorageRef(path ?? '', deletedPaths);
}

class _StaticIncidentsRepository extends Fake
    implements FirebaseIncidentRepository {
  _StaticIncidentsRepository(this.incidents);
  final List<IncidentModel> incidents;
  final List<DateTime> submittedIncidentTimes = <DateTime>[];

  @override
  bool isSignedInAs(UserModel user) => true;

  @override
  Stream<List<IncidentModel>> watchIncidents(UserModel user) async* {
    yield incidents;
  }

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
    submittedIncidentTimes.add(incidentTime);
    final submittedAt = DateTime.now();
    return IncidentModel(
      id: incidentId ?? 'INC-TIME-SUB',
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
      priority: IncidentModel.calculatePriority(category, isSevere: isSevere),
      incidentTime: incidentTime,
      createdAt: submittedAt,
      updatedAt: submittedAt,
    );
  }
}

class _FakeUnitsRepository extends Fake implements FirebaseUnitsRepository {
  @override
  Stream<List<Map<String, dynamic>>> watchUnits() =>
      const Stream<List<Map<String, dynamic>>>.empty();
  @override
  Stream<List<Map<String, dynamic>>> watchCallLogs() =>
      const Stream<List<Map<String, dynamic>>>.empty();
}

IncidentModel _sampleIncident({
  String id = 'INC-TIME-100',
  DateTime? incidentTime,
  DateTime? createdAt,
  String? assignedAgency = 'Bureau of Fire Protection (BFP Iloilo)',
}) {
  final reported = createdAt ?? DateTime(2026, 12, 6, 15, 30);
  return IncidentModel(
    id: id,
    reporterId: 'cit-001',
    reporterName: 'Maria Santos',
    reporterPhone: '+639171234567',
    category: 'Fire',
    description: 'Warehouse smoke reported near Jaro Plaza.',
    photoUrl: null,
    latitude: 10.7250,
    longitude: 122.5580,
    locationIsKnown: true,
    address: 'Lopez Jaena St., Jaro',
    barangay: 'Jaro - Plaza Rizal',
    city: AppConstants.targetCity,
    status: AppConstants.statusDispatched,
    priority: AppConstants.priorityHigh,
    assignedAgency: assignedAgency,
    incidentTime: incidentTime,
    createdAt: reported,
    updatedAt: reported,
  );
}

void main() {
  final occurredAt = DateTime(2026, 12, 5, 8, 15);
  final reportedAt = DateTime(2026, 12, 6, 15, 30);

  group('P1.2-C Option A — IncidentModel timestamps', () {
    test(
      'serializes incidentTime, deserializes Firestore Timestamp, keeps createdAt independent, handles legacy missing incidentTime, and supports copyWith',
      () {
        final model = _sampleIncident(
          incidentTime: occurredAt,
          createdAt: reportedAt,
        );

        final map = model.toMap();
        expect(map['incidentTime'], occurredAt.toIso8601String());
        expect(map['createdAt'], reportedAt.toIso8601String());
        expect(map['incidentTime'], isNot(map['createdAt']));

        final fromFirestore = IncidentModel.fromMap(<String, dynamic>{
          ...map,
          'incidentTime': Timestamp.fromDate(occurredAt),
          'createdAt': Timestamp.fromDate(reportedAt),
          'updatedAt': Timestamp.fromDate(reportedAt),
        });
        expect(fromFirestore.incidentTime, occurredAt);
        expect(fromFirestore.createdAt, reportedAt);

        final legacyMap = Map<String, dynamic>.from(map)..remove('incidentTime');
        final legacyModel = IncidentModel.fromMap(legacyMap);
        expect(legacyModel.incidentTime, isNull);
        expect(legacyModel.createdAt, reportedAt);
        expect(legacyModel.toMap().containsKey('incidentTime'), isFalse);

        final preserved = model.copyWith(status: AppConstants.statusVerified);
        expect(preserved.incidentTime, occurredAt);
        expect(preserved.createdAt, reportedAt);

        final newOccurrence = DateTime(2026, 12, 4, 21, 45);
        final updated = model.copyWith(incidentTime: newOccurrence);
        expect(updated.incidentTime, newOccurrence);
        expect(updated.createdAt, reportedAt);
      },
    );
  });

  group('P1.2-C Option A — FirebaseIncidentRepository timestamps & P0.1 preservation', () {
    final citizen = UserModel(
      uid: 'cit-repo-1',
      email: 'cit@auth.sugid.ph',
      fullName: 'Maria Santos',
      phoneNumber: '+639171234567',
      role: 'citizen',
      barangay: 'Jaro - Plaza Rizal',
      isActive: true,
      createdAt: DateTime(2026, 12, 1),
    );

    test(
      'writes selected incidentTime separately from server-generated createdAt/updatedAt and preserves P0.1 direct-create + recovery + photo cleanup',
      () async {
        final store = _InMemoryIncidentsStore()..currentUid = citizen.uid;
        final repo = FirebaseIncidentRepository(
          firestore: _FakeFirestore(store),
          auth: _FakeFirebaseAuth(_FakeAuthUser(citizen.uid)),
        );
        const draftId = 'INC-P12C-DRAFT-1';
        const photoPath = 'incident_photos/$draftId/cit-repo-1_1001.jpg';
        const photoUrl = 'https://storage.example.com/$photoPath';

        final created = await repo.submitIncident(
          reporter: citizen,
          category: 'Fire',
          description: 'Fire reported earlier this morning near Jaro Plaza.',
          reporterPhone: '+639171234567',
          barangay: 'Jaro - Plaza Rizal',
          latitude: 10.7250,
          longitude: 122.5580,
          locationIsKnown: true,
          address: 'Lopez Jaena St., Jaro',
          photoUrl: photoUrl,
          isSevere: false,
          incidentTime: occurredAt,
          incidentId: draftId,
        );

        expect(store.operations, <String>['set:$draftId', 'get(server):$draftId']);
        expect(store.lastSetPayload?['incidentTime'], Timestamp.fromDate(occurredAt));
        expect(store.lastSetPayload?['createdAt'], isA<FieldValue>());
        expect(store.lastSetPayload?['updatedAt'], isA<FieldValue>());
        expect(created.incidentTime, occurredAt);
        expect(created.createdAt, isNot(occurredAt));

        final recovered = await repo.submitIncident(
          reporter: citizen,
          category: 'Fire',
          description: 'Fire reported earlier this morning near Jaro Plaza.',
          reporterPhone: '+639171234567',
          barangay: 'Jaro - Plaza Rizal',
          latitude: 10.7250,
          longitude: 122.5580,
          locationIsKnown: true,
          address: 'Lopez Jaena St., Jaro',
          photoUrl: photoUrl,
          isSevere: false,
          incidentTime: occurredAt,
          incidentId: draftId,
        );
        expect(recovered.id, draftId);
        expect(recovered.incidentTime, occurredAt);

        final fakeStorage = _FakeStorage();
        final provider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
          storageService: FirebaseStorageService.forTesting(fakeStorage),
        )..setAuthenticatedUser(citizen);
        addTearDown(provider.dispose);

        store.nextSetError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Future incidentTime denied',
        );
        final deniedResult = await provider.submitIncident(
          reporterId: citizen.uid,
          reporterName: citizen.fullName,
          reporterPhone: '+639171234567',
          category: 'Fire',
          description: 'Fire reported near Jaro Plaza.',
          barangay: 'Jaro - Plaza Rizal',
          latitude: 10.7250,
          longitude: 122.5580,
          photoUrl: photoUrl,
          incidentId: 'INC-P12C-DENIED',
          photoStoragePath: 'incident_photos/INC-P12C-DENIED/cit-repo-1_1.jpg',
          incidentTime: occurredAt,
        );
        expect(deniedResult, isNull);
        expect(fakeStorage.deletedPaths, <String>[
          'incident_photos/INC-P12C-DENIED/cit-repo-1_1.jpg',
        ]);

        store.nextSetError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
          message: 'Network timeout',
        );
        final uncertainResult = await provider.submitIncident(
          reporterId: citizen.uid,
          reporterName: citizen.fullName,
          reporterPhone: '+639171234567',
          category: 'Fire',
          description: 'Fire reported near Jaro Plaza.',
          barangay: 'Jaro - Plaza Rizal',
          latitude: 10.7250,
          longitude: 122.5580,
          photoUrl: photoUrl,
          incidentId: 'INC-P12C-NET',
          photoStoragePath: 'incident_photos/INC-P12C-NET/cit-repo-1_1.jpg',
          incidentTime: occurredAt,
        );
        expect(uncertainResult, isNull);
        expect(
          fakeStorage.deletedPaths,
          isNot(contains('incident_photos/INC-P12C-NET/cit-repo-1_1.jpg')),
        );
      },
    );
  });

  group('P1.2-C Option A — Citizen reporting & Review occurrence time', () {
    testWidgets(
      'preserves citizen-selected occurrence time through Review, Back to Edit, and repository submission',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = UserModel(
          uid: 'cit-001',
          email: 'cit@auth.sugid.ph',
          fullName: 'Maria Santos',
          phoneNumber: '+639171234567',
          role: 'citizen',
          barangay: 'Jaro - Plaza Rizal',
          isActive: true,
          createdAt: DateTime(2026, 12, 1),
        );
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final authProvider = AuthProvider(authService);
        final repo = _StaticIncidentsRepository(const <IncidentModel>[]);
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        )..setAuthenticatedUser(citizen);
        final lifecycle = DraftPhotoLifecycle(deletePhoto: (_) async {});
        addTearDown(incidentProvider.dispose);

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
                '/citizen': (_) => const Scaffold(body: Text('Citizen Home')),
              },
              home: ReportScreen(
                initialIncidentDateTime: occurredAt,
                draftPhotoLifecycle: lifecycle,
                mapPickerBuilder:
                    ({
                      required initialLat,
                      required initialLng,
                      required initialBarangay,
                      required onLocationChanged,
                      required onAddressSelected,
                    }) => ElevatedButton(
                      key: const Key('pick-loc'),
                      onPressed: () {
                        onLocationChanged(10.725, 122.558, 'Jaro - Plaza Rizal');
                        onAddressSelected('Lopez Jaena St., Jaro');
                      },
                      child: const Text('Pick Location'),
                    ),
                photoUploader:
                    ({
                      required existingDraftIncidentId,
                      required reporterUid,
                    }) async => const ReportPhotoUploadResult(
                      incidentId: 'inc-time-review-1',
                      downloadUrl:
                          'https://storage.example.com/incident_photos/inc-time-review-1/cit-001_1.jpg',
                      storagePath:
                          'incident_photos/inc-time-review-1/cit-001_1.jpg',
                      fileName: 'scene.jpg',
                      sizeMb: 1.0,
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Fire'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pick-loc')));
        await tester.pumpAndSettle();
        final desc = find.byType(TextFormField).at(1);
        await tester.ensureVisible(desc);
        await tester.pumpAndSettle();
        await tester.enterText(
          desc,
          'Fire occurred earlier at 8:15 AM near Jaro Plaza.',
        );
        await tester.pumpAndSettle();
        final addPhoto = find.text('Add a photo of the scene');
        await tester.ensureVisible(addPhoto);
        await tester.pumpAndSettle();
        await tester.tap(addPhoto);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose File from Device'));
        await tester.pumpAndSettle();

        final reviewBtn = find.byKey(const Key('report-continue-review-button'));
        await tester.ensureVisible(reviewBtn);
        await tester.pumpAndSettle();
        await tester.tap(reviewBtn);
        await tester.pumpAndSettle();

        expect(find.text('Incident Occurred'), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('review-incident-datetime')))
              .data,
          'Dec 5, 2026 · 8:15 AM',
        );

        final backBtn = find.byKey(const Key('report-back-to-edit-button'));
        await tester.ensureVisible(backBtn);
        await tester.pumpAndSettle();
        await tester.tap(backBtn);
        await tester.pumpAndSettle();
        await tester.ensureVisible(reviewBtn);
        await tester.pumpAndSettle();
        await tester.tap(reviewBtn);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('review-incident-datetime')))
              .data,
          'Dec 5, 2026 · 8:15 AM',
        );

        final submitBtn = find.byKey(const Key('report-final-submit-button'));
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(repo.submittedIncidentTimes, <DateTime>[occurredAt]);
      },
    );

    testWidgets(
      'blocks progression to Review when selected occurrence time is in the future',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = UserModel(
          uid: 'cit-future-1',
          email: 'cit@auth.sugid.ph',
          fullName: 'Maria Santos',
          phoneNumber: '+639171234567',
          role: 'citizen',
          barangay: 'Jaro - Plaza Rizal',
          isActive: true,
          createdAt: DateTime(2026, 12, 1),
        );
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final authProvider = AuthProvider(authService);
        final repo = _StaticIncidentsRepository(const <IncidentModel>[]);
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        )..setAuthenticatedUser(citizen);
        final lifecycle = DraftPhotoLifecycle(deletePhoto: (_) async {});
        addTearDown(incidentProvider.dispose);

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
              home: ReportScreen(
                initialIncidentDateTime: DateTime.now().add(
                  const Duration(hours: 2),
                ),
                draftPhotoLifecycle: lifecycle,
                mapPickerBuilder:
                    ({
                      required initialLat,
                      required initialLng,
                      required initialBarangay,
                      required onLocationChanged,
                      required onAddressSelected,
                    }) => ElevatedButton(
                      key: const Key('pick-loc-future'),
                      onPressed: () {
                        onLocationChanged(10.725, 122.558, 'Jaro - Plaza Rizal');
                        onAddressSelected('Lopez Jaena St., Jaro');
                      },
                      child: const Text('Pick Location'),
                    ),
                photoUploader:
                    ({
                      required existingDraftIncidentId,
                      required reporterUid,
                    }) async => const ReportPhotoUploadResult(
                      incidentId: 'inc-time-future-1',
                      downloadUrl:
                          'https://storage.example.com/incident_photos/inc-time-future-1/cit-future-1_1.jpg',
                      storagePath:
                          'incident_photos/inc-time-future-1/cit-future-1_1.jpg',
                      fileName: 'scene.jpg',
                      sizeMb: 1.0,
                    ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Fire'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pick-loc-future')));
        await tester.pumpAndSettle();
        final desc = find.byType(TextFormField).at(1);
        await tester.ensureVisible(desc);
        await tester.pumpAndSettle();
        await tester.enterText(
          desc,
          'Attempted future occurrence timestamp should be blocked.',
        );
        await tester.pumpAndSettle();
        final addPhoto = find.text('Add a photo of the scene');
        await tester.ensureVisible(addPhoto);
        await tester.pumpAndSettle();
        await tester.tap(addPhoto);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose File from Device'));
        await tester.pumpAndSettle();

        final reviewBtn = find.byKey(const Key('report-continue-review-button'));
        await tester.ensureVisible(reviewBtn);
        await tester.pumpAndSettle();
        await tester.tap(reviewBtn);
        await tester.pumpAndSettle();

        expect(
          find.text('Incident date and time cannot be in the future.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('report-final-submit-button')), findsNothing);
        expect(repo.submittedIncidentTimes, isEmpty);
      },
    );
  });

  group('P1.2-C Option A — UI timestamp distinction & legacy fallback', () {
    testWidgets(
      'IncidentDetailScreen distinguishes occurrence time from reported time and shows legacy fallback safely',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final provider = IncidentProvider(IncidentService())
          ..selectIncident(
            _sampleIncident(incidentTime: occurredAt, createdAt: reportedAt),
          );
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

        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('detail-incident-occurred-time')))
              .data,
          'Incident occurred: 2026-12-05 at 08:15',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('detail-incident-reported-time')))
              .data,
          'Reported to SUGID: 2026-12-06 at 15:30',
        );

        provider.selectIncident(
          _sampleIncident(incidentTime: null, createdAt: reportedAt),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('detail-incident-occurred-time')))
              .data,
          'Incident occurrence time unavailable',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('detail-incident-reported-time')))
              .data,
          'Reported to SUGID: 2026-12-06 at 15:30',
        );
      },
    );

    testWidgets(
      'Citizen Home Activity labels Reported vs Occurred without mislabeling legacy docs',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = UserModel(
          uid: 'cit-001',
          email: 'cit@auth.sugid.ph',
          fullName: 'Maria Santos',
          phoneNumber: '+639171234567',
          role: 'citizen',
          barangay: 'Jaro - Plaza Rizal',
          isActive: true,
          createdAt: DateTime(2026, 12, 1),
        );
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final repo = _StaticIncidentsRepository(<IncidentModel>[
          _sampleIncident(
            id: 'INC-WITH-TIME',
            incidentTime: occurredAt,
            createdAt: reportedAt,
          ),
          _sampleIncident(
            id: 'INC-LEGACY-ACT',
            incidentTime: null,
            createdAt: reportedAt,
          ),
        ]);
        final provider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        )..setAuthenticatedUser(citizen);
        final advisoryProvider = AdvisoryProvider(AdvisoryService());
        addTearDown(provider.dispose);
        addTearDown(advisoryProvider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(
                value: AuthProvider(authService),
              ),
              ChangeNotifierProvider<IncidentProvider>.value(value: provider),
              ChangeNotifierProvider<AdvisoryProvider>.value(
                value: advisoryProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const HomeScreen(initialNavIndex: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('activity-reported-time-INC-WITH-TIME')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('activity-occurred-time-INC-WITH-TIME')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('activity-reported-time-INC-LEGACY-ACT')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('activity-occurred-time-INC-LEGACY-ACT')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'DispatcherDashboard distinguishes Occurred vs Reported and handles legacy docs safely',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final dispatcher = UserModel(
          uid: 'disp-1',
          email: 'disp@iloilo.gov.test',
          fullName: 'Dispatcher One',
          role: 'dispatcher',
          isActive: true,
          createdAt: DateTime(2026, 12, 1),
        );
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(dispatcher);
        final repo = _StaticIncidentsRepository(<IncidentModel>[
          _sampleIncident(
            id: 'INC-DISP-TIME',
            incidentTime: occurredAt,
            createdAt: reportedAt,
          ),
          _sampleIncident(
            id: 'INC-DISP-LEG',
            incidentTime: null,
            createdAt: reportedAt,
          ),
        ]);
        final provider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        )..setAuthenticatedUser(dispatcher);
        addTearDown(provider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(
                value: AuthProvider(authService),
              ),
              ChangeNotifierProvider<IncidentProvider>.value(value: provider),
              Provider<FirebaseUnitsRepository>.value(
                value: _FakeUnitsRepository(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: DispatcherDashboard(
                mapBuilder: (_, _, _) => const SizedBox.expand(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('JARO - PLAZA RIZAL').first);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('dispatcher-incident-reported-time')),
              )
              .data,
          contains('Reported:'),
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('dispatcher-incident-occurred-time')),
              )
              .data,
          contains('Occurred:'),
        );

        await tester.tap(find.textContaining('JARO - PLAZA RIZAL').last);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('dispatcher-incident-occurred-time')),
              )
              .data,
          'Incident occurrence time unavailable',
        );
      },
    );

    testWidgets(
      'AgencyDashboard distinguishes Incident occurred vs Reported to SUGID and handles legacy docs safely',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const agency = 'Bureau of Fire Protection (BFP Iloilo)';
        final agencyUser = UserModel(
          uid: 'bfp-1',
          email: 'bfp@iloilo.gov.test',
          fullName: 'BFP Duty Officer',
          role: 'agency',
          department: agency,
          isActive: true,
          createdAt: DateTime(2026, 12, 1),
        );
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(agencyUser);
        final repo = _StaticIncidentsRepository(<IncidentModel>[
          _sampleIncident(
            id: 'INC-AG-TIME',
            incidentTime: occurredAt,
            createdAt: reportedAt,
            assignedAgency: agency,
          ),
          _sampleIncident(
            id: 'INC-AG-LEG',
            incidentTime: null,
            createdAt: reportedAt,
            assignedAgency: agency,
          ),
        ]);
        final provider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        )..setAuthenticatedUser(agencyUser);
        addTearDown(provider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(
                value: AuthProvider(authService),
              ),
              ChangeNotifierProvider<IncidentProvider>.value(value: provider),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: AgencyDashboard(
                mapBuilder: (_, _, _) => const SizedBox.expand(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final occurredTile = find.byKey(
          const Key('agency-incident-occurred-time'),
        );
        final reportedTile = find.byKey(
          const Key('agency-incident-reported-time'),
        );
        expect(
          find.descendant(
            of: occurredTile,
            matching: find.text('Dec 5, 2026 · 8:15 AM'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: reportedTile,
            matching: find.text('Dec 6, 2026 · 3:30 PM'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Fire · INC-AG-LEG'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: occurredTile,
            matching: find.text('Incident occurrence time unavailable'),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
