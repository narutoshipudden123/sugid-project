import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sugid/models/incident_model.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/services/draft_photo_lifecycle.dart';
import 'package:sugid/services/firebase_incident_repository.dart';
import 'package:sugid/services/firebase_storage_service.dart';
import 'package:sugid/services/incident_service.dart';

class _FakeReference extends Fake implements Reference {
  _FakeReference(this._fullPath, this._deletedPaths, this._deleteError);

  final String _fullPath;
  final List<String> _deletedPaths;
  final Object? _deleteError;

  @override
  String get fullPath => _fullPath;

  @override
  Reference child(String path) {
    final normalized = _fullPath.isEmpty ? path : '$_fullPath/$path';
    return _FakeReference(normalized, _deletedPaths, _deleteError);
  }

  @override
  Future<void> delete() async {
    if (_deleteError != null) {
      throw _deleteError;
    }
    _deletedPaths.add(_fullPath);
  }
}

class _FakeStorage extends Fake implements FirebaseStorage {
  final List<String> deletedPaths = <String>[];
  Object? deleteError;

  @override
  Reference ref([String? path]) =>
      _FakeReference(path ?? '', deletedPaths, deleteError);
}

class _FakeIncidentRepository extends Fake
    implements FirebaseIncidentRepository {
  _FakeIncidentRepository({this.submitError});

  final Object? submitError;

  @override
  bool isSignedInAs(UserModel user) => true;

  @override
  Stream<List<IncidentModel>> watchIncidents(UserModel user) =>
      const Stream<List<IncidentModel>>.empty();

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
    if (submitError != null) {
      throw submitError!;
    }
    return IncidentModel(
      id: incidentId ?? 'inc-created',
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
      createdAt: incidentTime,
      updatedAt: incidentTime,
    );
  }
}

void main() {
  const incidentId = 'inc-draft-1';
  const ownerUid = 'citizen-uid-1';
  const photoA = 'incident_photos/inc-draft-1/citizen-uid-1_1001.jpg';
  const photoB = 'incident_photos/inc-draft-1/citizen-uid-1_1002.jpg';

  group('DraftPhotoLifecycle', () {
    test('1. replacing a draft photo deletes only the previous draft path', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      final first = await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      expect(first.attached, isTrue);
      expect(deleted, isEmpty);

      final second = await lifecycle.onUploadCompleted(
        storagePath: photoB,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      expect(second.attached, isTrue);
      expect(second.previousDeleted, isTrue);
      expect(lifecycle.currentStoragePath, photoB);
      expect(lifecycle.state, DraftPhotoState.draft);
      expect(deleted, <String>[photoA]);
    });

    test('2. removing a draft photo deletes the exact path and clears state', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      await lifecycle.removeCurrentDraft();

      expect(deleted, <String>[photoA]);
      expect(lifecycle.currentStoragePath, isNull);
      expect(lifecycle.state, DraftPhotoState.empty);
    });

    test('3. disposing with an unsubmitted draft cleans up the abandoned photo', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      await lifecycle.onDispose();

      expect(deleted, <String>[photoA]);
      expect(lifecycle.currentStoragePath, isNull);
      expect(lifecycle.state, DraftPhotoState.empty);
    });

    test('4. successful submission followed by disposal never deletes photo', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      expect(lifecycle.beginSubmission(), isTrue);
      lifecycle.markSubmitted();
      await lifecycle.onDispose();

      expect(lifecycle.state, DraftPhotoState.committed);
      expect(deleted, isEmpty);
    });

    test('5a. confirmed failed submission cleaned by provider is not deleted twice', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      lifecycle.beginSubmission();
      await lifecycle.markSubmissionFailed(
        confirmedNotPersisted: true,
        alreadyCleaned: true,
      );
      await lifecycle.onDispose();

      expect(deleted, isEmpty);
      expect(lifecycle.state, DraftPhotoState.empty);
    });

    test('5b. uncertain failed submission never deletes photo even on dispose', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      lifecycle.beginSubmission();
      await lifecycle.markSubmissionFailed(
        confirmedNotPersisted: false,
        alreadyCleaned: false,
      );
      await lifecycle.onDispose();

      expect(lifecycle.state, DraftPhotoState.uncertain);
      expect(deleted, isEmpty);
    });

    test('6a. concurrent submission and disposal preserves photo when submit succeeds', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      lifecycle.beginSubmission();

      await lifecycle.onDispose();
      expect(deleted, isEmpty);

      lifecycle.markSubmitted();
      expect(lifecycle.state, DraftPhotoState.committed);
      expect(deleted, isEmpty);
    });

    test('6b. concurrent submission and disposal cleans up only on confirmed failure', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      lifecycle.beginSubmission();

      await lifecycle.onDispose();
      expect(deleted, isEmpty);

      await lifecycle.markSubmissionFailed(
        confirmedNotPersisted: true,
        alreadyCleaned: false,
      );
      expect(deleted, <String>[photoA]);
      expect(lifecycle.state, DraftPhotoState.empty);
    });

    test('7. upload completing after disposal immediately cleans up orphaned photo', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      await lifecycle.onDispose();
      final outcome = await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );

      expect(outcome.attached, isFalse);
      expect(lifecycle.currentStoragePath, isNull);
      expect(deleted, <String>[photoA]);
    });

    test('8. repeated cleanup attempts invoke delete at most once per path', () async {
      var deleteCalls = 0;
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async {
          deleteCalls++;
        },
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );

      await Future.wait(<Future<void>>[
        lifecycle.onDispose(),
        lifecycle.onDispose(),
      ]);
      await lifecycle.onDispose();

      expect(deleteCalls, 1);
    });

    test('9. cleanup failure during dispose or replace does not crash app', () async {
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (_) async => throw FirebaseException(
          plugin: 'firebase_storage',
          code: 'unknown',
          message: 'Transient storage error',
        ),
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      final replaceOutcome = await lifecycle.onUploadCompleted(
        storagePath: photoB,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      expect(replaceOutcome.attached, isTrue);
      expect(replaceOutcome.previousDeleted, isFalse);

      await expectLater(lifecycle.onDispose(), completes);
    });

    test('10. submitted evidence and non-owned paths are never deleted', () async {
      final deleted = <String>[];
      final lifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );

      await lifecycle.onUploadCompleted(
        storagePath: photoA,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      lifecycle.beginSubmission();
      lifecycle.markSubmitted();

      await lifecycle.removeCurrentDraft();
      await lifecycle.markSubmissionFailed(
        confirmedNotPersisted: true,
        alreadyCleaned: false,
      );
      await lifecycle.onDispose();

      expect(deleted, isEmpty);

      final otherUserLifecycle = DraftPhotoLifecycle(
        deletePhoto: (path) async => deleted.add(path),
      );
      await otherUserLifecycle.onUploadCompleted(
        storagePath: 'incident_photos/other-inc/other-user_999.jpg',
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      await otherUserLifecycle.onDispose();

      expect(deleted, isEmpty);
    });

    test(
      '11. replacing photo after uncertain failure keeps Photo A protected and attaches Photo B as active draft',
      () async {
        const photoC = 'incident_photos/inc-draft-1/citizen-uid-1_1003.jpg';
        final deleted = <String>[];
        final lifecycle = DraftPhotoLifecycle(
          deletePhoto: (path) async => deleted.add(path),
        );

        await lifecycle.onUploadCompleted(
          storagePath: photoA,
          incidentId: incidentId,
          ownerUid: ownerUid,
        );
        expect(lifecycle.beginSubmission(), isTrue);
        await lifecycle.markSubmissionFailed(
          confirmedNotPersisted: false,
          alreadyCleaned: false,
        );
        expect(lifecycle.state, DraftPhotoState.uncertain);

        final outcomeB = await lifecycle.onUploadCompleted(
          storagePath: photoB,
          incidentId: incidentId,
          ownerUid: ownerUid,
        );
        expect(outcomeB.attached, isTrue);
        expect(outcomeB.previousDeleted, isTrue);
        expect(lifecycle.state, DraftPhotoState.draft);
        expect(lifecycle.currentStoragePath, photoB);
        expect(deleted, isEmpty);

        final outcomeC = await lifecycle.onUploadCompleted(
          storagePath: photoC,
          incidentId: incidentId,
          ownerUid: ownerUid,
        );
        expect(outcomeC.attached, isTrue);
        expect(outcomeC.previousDeleted, isTrue);
        expect(lifecycle.currentStoragePath, photoC);
        expect(deleted, <String>[photoB]);

        await lifecycle.onDispose();
        expect(deleted, <String>[photoB, photoC]);
        expect(deleted, isNot(contains(photoA)));
      },
    );

    test(
      '12. late upload during submitting or committed state is rejected and cleaned without replacing active photo',
      () async {
        final deleted = <String>[];
        final lifecycle = DraftPhotoLifecycle(
          deletePhoto: (path) async => deleted.add(path),
        );

        await lifecycle.onUploadCompleted(
          storagePath: photoA,
          incidentId: incidentId,
          ownerUid: ownerUid,
        );
        expect(lifecycle.beginSubmission(), isTrue);

        final duringSubmit = await lifecycle.onUploadCompleted(
          storagePath: photoB,
          incidentId: incidentId,
          ownerUid: ownerUid,
        );
        expect(duringSubmit.attached, isFalse);
        expect(lifecycle.state, DraftPhotoState.submitting);
        expect(lifecycle.currentStoragePath, photoA);
        expect(deleted, <String>[photoB]);

        lifecycle.markSubmitted();
        const photoC = 'incident_photos/inc-draft-1/citizen-uid-1_1003.jpg';
        final afterCommit = await lifecycle.onUploadCompleted(
          storagePath: photoC,
          incidentId: incidentId,
          ownerUid: ownerUid,
        );
        expect(afterCommit.attached, isFalse);
        expect(lifecycle.state, DraftPhotoState.committed);
        expect(lifecycle.currentStoragePath, photoA);
        expect(deleted, <String>[photoB, photoC]);
        expect(deleted, isNot(contains(photoA)));
      },
    );
  });

  group('IncidentProvider failed submission photo cleanup', () {
    final citizen = UserModel(
      uid: ownerUid,
      email: '',
      fullName: 'Juan Dela Cruz',
      phoneNumber: '+639171234567',
      role: 'citizen',
      barangay: 'Jaro',
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
    );

    test('deletes draft photo on confirmed Firestore permission-denied failure', () async {
      final fakeStorage = _FakeStorage();
      final storageService = FirebaseStorageService.forTesting(fakeStorage);
      final provider = IncidentProvider(
        IncidentService(),
        firebaseRepository: _FakeIncidentRepository(
          submitError: FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message: 'Denied',
          ),
        ),
        storageService: storageService,
      );
      provider.setAuthenticatedUser(citizen);

      final result = await provider.submitIncident(
        reporterId: citizen.uid,
        reporterName: citizen.fullName,
        reporterPhone: citizen.phoneNumber!,
        category: 'Fire',
        description: 'Fire reported near the end of the street.',
        barangay: 'Jaro',
        latitude: 10.7202,
        longitude: 122.5621,
        photoUrl: 'https://storage.example/$photoA',
        incidentId: incidentId,
        photoStoragePath: photoA,
      );

      expect(result, isNull);
      expect(provider.lastSubmissionFailureConfirmed, isTrue);
      expect(provider.lastSubmissionPhotoCleaned, isTrue);
      expect(fakeStorage.deletedPaths, <String>[photoA]);
    });

    test('does NOT delete photo on uncertain unavailable/network failure', () async {
      final fakeStorage = _FakeStorage();
      final storageService = FirebaseStorageService.forTesting(fakeStorage);
      final provider = IncidentProvider(
        IncidentService(),
        firebaseRepository: _FakeIncidentRepository(
          submitError: FirebaseException(
            plugin: 'cloud_firestore',
            code: 'unavailable',
            message: 'Network timeout',
          ),
        ),
        storageService: storageService,
      );
      provider.setAuthenticatedUser(citizen);

      final result = await provider.submitIncident(
        reporterId: citizen.uid,
        reporterName: citizen.fullName,
        reporterPhone: citizen.phoneNumber!,
        category: 'Fire',
        description: 'Fire reported near the end of the street.',
        barangay: 'Jaro',
        latitude: 10.7202,
        longitude: 122.5621,
        photoUrl: 'https://storage.example/$photoA',
        incidentId: incidentId,
        photoStoragePath: photoA,
      );

      expect(result, isNull);
      expect(provider.lastSubmissionFailureConfirmed, isFalse);
      expect(provider.lastSubmissionPhotoCleaned, isFalse);
      expect(fakeStorage.deletedPaths, isEmpty);
    });
  });
}
