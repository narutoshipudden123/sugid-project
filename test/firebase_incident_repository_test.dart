import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/services/firebase_incident_repository.dart';
import 'package:sugid/services/firebase_storage_service.dart';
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
    bool hasPendingWrites = false,
  }) : _data = data == null ? null : Map<String, dynamic>.from(data),
       metadata = _FakeSnapshotMetadata(hasPendingWrites: hasPendingWrites);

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

class _RuleAwareIncidentsStore {
  final Map<String, Map<String, dynamic>> docs = <String, Map<String, dynamic>>{};
  final List<String> operations = <String>[];
  Map<String, dynamic>? lastSetPayload;
  String? currentUid;
  int _autoIdCounter = 0;

  Object? nextSetError;
  Object? nextGetError;
  bool bypassReadOwnershipRule = false;

  String nextAutoId() => 'auto-inc-${++_autoIdCounter}';

  Future<void> handleSet(String docId, Map<String, dynamic> data) async {
    operations.add('set:$docId');
    lastSetPayload = Map<String, dynamic>.from(data);

    final forcedError = nextSetError;
    if (forcedError != null) {
      nextSetError = null;
      throw forcedError;
    }

    if (docs.containsKey(docId)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Citizens cannot update an existing incident document.',
      );
    }

    final stored = Map<String, dynamic>.from(data);
    final serverNow = Timestamp.now();
    if (stored['createdAt'] is FieldValue) {
      stored['createdAt'] = serverNow;
    }
    if (stored['updatedAt'] is FieldValue) {
      stored['updatedAt'] = serverNow;
    }
    docs[docId] = stored;
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> handleGet(
    String docId,
    GetOptions? options,
  ) async {
    final sourceTag = options?.source == Source.server ? 'server' : 'default';
    operations.add('get($sourceTag):$docId');

    final forcedError = nextGetError;
    if (forcedError != null) {
      nextGetError = null;
      throw forcedError;
    }

    final existing = docs[docId];
    if (existing == null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message:
            'Missing or insufficient permissions (nonexistent incident read).',
      );
    }

    if (!bypassReadOwnershipRule && existing['reporterId'] != currentUid) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Citizens may only read their own incidents.',
      );
    }

    return _FakeDocumentSnapshot(
      id: docId,
      exists: true,
      data: existing,
      hasPendingWrites: false,
    );
  }
}

// ignore: subtype_of_sealed_class
class _FakeIncidentDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeIncidentDocRef(this.id, this._store);

  @override
  final String id;
  final _RuleAwareIncidentsStore _store;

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

  final _RuleAwareIncidentsStore _store;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _FakeIncidentDocRef(path ?? _store.nextAutoId(), _store);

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

  final _RuleAwareIncidentsStore _store;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    expect(collectionPath, 'incidents');
    return _FakeIncidentsCollection(_store);
  }
}

class _FakeStorageReference extends Fake implements Reference {
  _FakeStorageReference(this._fullPath, this._deletedPaths);

  final String _fullPath;
  final List<String> _deletedPaths;

  @override
  String get fullPath => _fullPath;

  @override
  Reference child(String path) {
    final normalized = _fullPath.isEmpty ? path : '$_fullPath/$path';
    return _FakeStorageReference(normalized, _deletedPaths);
  }

  @override
  Future<void> delete() async {
    _deletedPaths.add(_fullPath);
  }
}

class _FakeStorage extends Fake implements FirebaseStorage {
  final List<String> deletedPaths = <String>[];

  @override
  Reference ref([String? path]) =>
      _FakeStorageReference(path ?? '', deletedPaths);
}

void main() {
  const citizenUid = 'citizen-uid-new001';
  const draftIncidentId = 'inc-draft-new001';
  const photoStoragePath =
      'incident_photos/$draftIncidentId/${citizenUid}_1700000000000.jpg';
  const photoUrl = 'https://storage.example/$photoStoragePath';
  const description = 'Smoke and flames coming from a warehouse roof.';
  const address = 'Calle Real corner Iznart St.';
  const barangay = 'City Proper - Calle Real';
  const latitude = 10.7202;
  const longitude = 122.5621;

  final citizen = UserModel(
    uid: citizenUid,
    email: '',
    fullName: 'Juan Dela Cruz',
    phoneNumber: '+639171234567',
    role: 'citizen',
    barangay: barangay,
    isActive: true,
    createdAt: DateTime(2026, 1, 1),
  );

  late _RuleAwareIncidentsStore store;
  late FirebaseIncidentRepository repository;

  setUp(() {
    store = _RuleAwareIncidentsStore()..currentUid = citizenUid;
    repository = FirebaseIncidentRepository(
      firestore: _FakeFirestore(store),
      auth: _FakeFirebaseAuth(_FakeAuthUser(citizenUid)),
    );
  });

  group('FirebaseIncidentRepository.submitIncident (NEW-001)', () {
    test(
      '1 & 2. fresh submission succeeds without pre-create get() and reuses draft incidentId',
      () async {
        final created = await repository.submitIncident(
          reporter: citizen,
          category: 'Fire',
          description: description,
          reporterPhone: citizen.phoneNumber!,
          barangay: barangay,
          latitude: latitude,
          longitude: longitude,
          locationIsKnown: true,
          address: address,
          photoUrl: photoUrl,
          isSevere: false,
          incidentTime: DateTime(2026, 12, 6, 12, 0),
          incidentId: draftIncidentId,
        );

        expect(created.id, draftIncidentId);
        expect(created.reporterId, citizenUid);
        expect(created.photoUrl, photoUrl);
        expect(store.operations, <String>[
          'set:$draftIncidentId',
          'get(server):$draftIncidentId',
        ]);
        expect(store.docs.containsKey(draftIncidentId), isTrue);
      },
    );

    test(
      '3. recovers previously committed submission after duplicate-write permission-denied',
      () async {
        await repository.submitIncident(
          reporter: citizen,
          category: 'Fire',
          description: description,
          reporterPhone: citizen.phoneNumber!,
          barangay: barangay,
          latitude: latitude,
          longitude: longitude,
          locationIsKnown: true,
          address: address,
          photoUrl: photoUrl,
          isSevere: false,
          incidentTime: DateTime(2026, 12, 6, 12, 0),
          incidentId: draftIncidentId,
        );
        store.docs[draftIncidentId]!['status'] = AppConstants.statusVerified;
        store.operations.clear();

        final recovered = await repository.submitIncident(
          reporter: citizen,
          category: 'Fire',
          description: description,
          reporterPhone: citizen.phoneNumber!,
          barangay: barangay,
          latitude: latitude,
          longitude: longitude,
          locationIsKnown: true,
          address: address,
          photoUrl: photoUrl,
          isSevere: false,
          incidentTime: DateTime(2026, 12, 6, 12, 1),
          incidentId: draftIncidentId,
        );

        expect(recovered.id, draftIncidentId);
        expect(recovered.reporterId, citizenUid);
        expect(recovered.photoUrl, photoUrl);
        expect(recovered.status, AppConstants.statusVerified);
        expect(recovered.isServerConfirmed, isTrue);
        expect(store.operations, <String>[
          'set:$draftIncidentId',
          'get(server):$draftIncidentId',
        ]);
      },
    );

    test(
      '4. rejects recovery and rethrows original error for unrelated existing document',
      () async {
        store.docs[draftIncidentId] = <String, dynamic>{
          'id': draftIncidentId,
          'reporterId': citizenUid,
          'reporterName': citizen.fullName,
          'reporterPhone': citizen.phoneNumber,
          'category': 'Flood',
          'description': 'A completely different flood report at another site.',
          'photoUrl': 'https://storage.example/incident_photos/other/photo.jpg',
          'latitude': 10.7500,
          'longitude': 122.5800,
          'locationIsKnown': true,
          'address': 'Other Street',
          'barangay': 'Jaro - Plaza Rizal',
          'city': AppConstants.targetCity,
          'status': AppConstants.statusPending,
          'priority': AppConstants.priorityStandard,
          'statusHistory': <Map<String, dynamic>>[],
          'coReporters': <Map<String, dynamic>>[],
          'createdAt': Timestamp.now(),
          'updatedAt': Timestamp.now(),
        };

        await expectLater(
          () => repository.submitIncident(
            reporter: citizen,
            category: 'Fire',
            description: description,
            reporterPhone: citizen.phoneNumber!,
            barangay: barangay,
            latitude: latitude,
            longitude: longitude,
            locationIsKnown: true,
            address: address,
            photoUrl: photoUrl,
            isSevere: false,
            incidentTime: DateTime(2026, 12, 6, 12, 0),
            incidentId: draftIncidentId,
          ),
          throwsA(
            isA<FirebaseException>().having(
              (e) => e.code,
              'code',
              'permission-denied',
            ),
          ),
        );
      },
    );

    test(
      '4b. rejects recovery if existing document belongs to another reporter even if readable',
      () async {
        store.bypassReadOwnershipRule = true;
        store.docs[draftIncidentId] = <String, dynamic>{
          'id': draftIncidentId,
          'reporterId': 'other-citizen-uid',
          'reporterName': 'Other Citizen',
          'reporterPhone': '+639189999999',
          'category': 'Fire',
          'description': description,
          'photoUrl': photoUrl,
          'latitude': latitude,
          'longitude': longitude,
          'locationIsKnown': true,
          'address': address,
          'barangay': barangay,
          'city': AppConstants.targetCity,
          'status': AppConstants.statusPending,
          'priority': AppConstants.priorityHigh,
          'statusHistory': <Map<String, dynamic>>[],
          'coReporters': <Map<String, dynamic>>[],
          'createdAt': Timestamp.now(),
          'updatedAt': Timestamp.now(),
        };

        await expectLater(
          () => repository.submitIncident(
            reporter: citizen,
            category: 'Fire',
            description: description,
            reporterPhone: citizen.phoneNumber!,
            barangay: barangay,
            latitude: latitude,
            longitude: longitude,
            locationIsKnown: true,
            address: address,
            photoUrl: photoUrl,
            isSevere: false,
            incidentTime: DateTime(2026, 12, 6, 12, 0),
            incidentId: draftIncidentId,
          ),
          throwsA(
            isA<FirebaseException>().having(
              (e) => e.code,
              'code',
              'permission-denied',
            ),
          ),
        );
      },
    );

    test(
      '5. preserves original permission-denied write error when recovery read fails',
      () async {
        final originalWriteError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Original create rule rejection',
        );
        store.nextSetError = originalWriteError;
        store.nextGetError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
          message: 'Secondary recovery read failure',
        );

        await expectLater(
          () => repository.submitIncident(
            reporter: citizen,
            category: 'Fire',
            description: description,
            reporterPhone: citizen.phoneNumber!,
            barangay: barangay,
            latitude: latitude,
            longitude: longitude,
            locationIsKnown: true,
            address: address,
            photoUrl: photoUrl,
            isSevere: false,
            incidentTime: DateTime(2026, 12, 6, 12, 0),
            incidentId: draftIncidentId,
          ),
          throwsA(
            same(originalWriteError),
          ),
        );
      },
    );

    test(
      '6. unavailable network error propagates as uncertain failure without recovery read',
      () async {
        store.nextSetError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
          message: 'Network temporarily unreachable',
        );

        await expectLater(
          () => repository.submitIncident(
            reporter: citizen,
            category: 'Fire',
            description: description,
            reporterPhone: citizen.phoneNumber!,
            barangay: barangay,
            latitude: latitude,
            longitude: longitude,
            locationIsKnown: true,
            address: address,
            photoUrl: photoUrl,
            isSevere: false,
            incidentTime: DateTime(2026, 12, 6, 12, 0),
            incidentId: draftIncidentId,
          ),
          throwsA(
            isA<FirebaseException>().having((e) => e.code, 'code', 'unavailable'),
          ),
        );

        expect(store.operations, <String>['set:$draftIncidentId']);
      },
    );

    test(
      '7 & 8. preserves exact existing incident schema, fields, timestamps, and photoUrl',
      () async {
        await repository.submitIncident(
          reporter: citizen,
          category: 'Fire',
          description: description,
          reporterPhone: citizen.phoneNumber!,
          barangay: barangay,
          latitude: latitude,
          longitude: longitude,
          locationIsKnown: true,
          address: address,
          photoUrl: photoUrl,
          isSevere: false,
          incidentTime: DateTime(2026, 12, 6, 12, 0),
          incidentId: draftIncidentId,
        );

        final payload = store.lastSetPayload!;
        expect(
          payload.keys.toSet(),
          equals(<String>{
            'id',
            'reporterId',
            'reporterName',
            'reporterPhone',
            'category',
            'description',
            'photoUrl',
            'latitude',
            'longitude',
            'locationIsKnown',
            'address',
            'barangay',
            'city',
            'status',
            'priority',
            'assignedAgency',
            'assignedResponderId',
            'resolutionNotes',
            'statusHistory',
            'coReporters',
            'incidentTime',
            'createdAt',
            'updatedAt',
          }),
        );
        expect(payload.containsKey('isServerConfirmed'), isFalse);
        expect(payload['id'], draftIncidentId);
        expect(payload['reporterId'], citizenUid);
        expect(payload['category'], 'Fire');
        expect(payload['description'], description);
        expect(payload['photoUrl'], photoUrl);
        expect(payload['locationIsKnown'], isTrue);
        expect(payload['city'], AppConstants.targetCity);
        expect(payload['status'], AppConstants.statusPending);
        expect(payload['priority'], AppConstants.priorityHigh);
        expect(payload['assignedAgency'], isNull);
        expect(payload['assignedResponderId'], isNull);
        expect(payload['resolutionNotes'], isNull);
        expect(payload['coReporters'], isEmpty);
        expect(
          payload['incidentTime'],
          Timestamp.fromDate(DateTime(2026, 12, 6, 12, 0)),
        );
        expect(payload['createdAt'], isA<FieldValue>());
        expect(payload['updatedAt'], isA<FieldValue>());

        final history = payload['statusHistory'] as List<dynamic>;
        expect(history, hasLength(1));
        final firstEntry = history.single as Map<String, dynamic>;
        expect(firstEntry['status'], AppConstants.statusPending);
        expect(firstEntry['changedById'], citizenUid);
        expect(firstEntry['changedByName'], citizen.fullName);
        expect(firstEntry['timestamp'], isA<Timestamp>());
      },
    );
  });

  group('IncidentProvider + FirebaseIncidentRepository photo cleanup (NEW-001)', () {
    late _FakeStorage fakeStorage;
    late IncidentProvider provider;

    setUp(() {
      fakeStorage = _FakeStorage();
      provider = IncidentProvider(
        IncidentService(),
        firebaseRepository: repository,
        storageService: FirebaseStorageService.forTesting(fakeStorage),
      );
      provider.setAuthenticatedUser(citizen);
    });

    test(
      'confirmed permission-denied on fresh create still cleans up draft photo',
      () async {
        store.nextSetError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Inactive citizen cannot create incident.',
        );

        final result = await provider.submitIncident(
          reporterId: citizen.uid,
          reporterName: citizen.fullName,
          reporterPhone: citizen.phoneNumber!,
          category: 'Fire',
          description: description,
          barangay: barangay,
          latitude: latitude,
          longitude: longitude,
          address: address,
          photoUrl: photoUrl,
          incidentId: draftIncidentId,
          photoStoragePath: photoStoragePath,
        );

        expect(result, isNull);
        expect(provider.lastSubmissionFailureConfirmed, isTrue);
        expect(provider.lastSubmissionPhotoCleaned, isTrue);
        expect(fakeStorage.deletedPaths, <String>[photoStoragePath]);
      },
    );

    test(
      'uncertain unavailable failure during server confirmation preserves photo',
      () async {
        store.nextGetError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
          message: 'Client is offline',
        );

        final result = await provider.submitIncident(
          reporterId: citizen.uid,
          reporterName: citizen.fullName,
          reporterPhone: citizen.phoneNumber!,
          category: 'Fire',
          description: description,
          barangay: barangay,
          latitude: latitude,
          longitude: longitude,
          address: address,
          photoUrl: photoUrl,
          incidentId: draftIncidentId,
          photoStoragePath: photoStoragePath,
        );

        expect(result, isNull);
        expect(provider.lastSubmissionFailureConfirmed, isFalse);
        expect(provider.lastSubmissionPhotoCleaned, isFalse);
        expect(fakeStorage.deletedPaths, isEmpty);
      },
    );

    test(
      'successful idempotent retry recovery preserves photo and does not trigger deletion',
      () async {
        store.nextGetError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
          message: 'Timed out before confirmation',
        );
        final firstResult = await provider.submitIncident(
          reporterId: citizen.uid,
          reporterName: citizen.fullName,
          reporterPhone: citizen.phoneNumber!,
          category: 'Fire',
          description: description,
          barangay: barangay,
          latitude: latitude,
          longitude: longitude,
          address: address,
          photoUrl: photoUrl,
          incidentId: draftIncidentId,
          photoStoragePath: photoStoragePath,
        );
        expect(firstResult, isNull);
        expect(fakeStorage.deletedPaths, isEmpty);

        final retryResult = await provider.submitIncident(
          reporterId: citizen.uid,
          reporterName: citizen.fullName,
          reporterPhone: citizen.phoneNumber!,
          category: 'Fire',
          description: description,
          barangay: barangay,
          latitude: latitude,
          longitude: longitude,
          address: address,
          photoUrl: photoUrl,
          incidentId: draftIncidentId,
          photoStoragePath: photoStoragePath,
        );

        expect(retryResult, isNotNull);
        expect(retryResult!.id, draftIncidentId);
        expect(retryResult.photoUrl, photoUrl);
        expect(provider.lastSubmissionPhotoCleaned, isFalse);
        expect(fakeStorage.deletedPaths, isEmpty);
      },
    );
  });
}
