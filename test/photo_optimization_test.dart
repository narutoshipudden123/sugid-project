import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sugid/services/firebase_storage_service.dart';
import 'package:sugid/services/photo_optimization_service.dart';

class _FakeTaskSnapshot extends Fake implements TaskSnapshot {}

class _FakeUploadTask extends Fake implements UploadTask {
  _FakeUploadTask(this._future);

  final Future<TaskSnapshot> _future;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(TaskSnapshot value) onValue, {
    Function? onError,
  }) => _future.then(onValue, onError: onError);
}

class _FakeReference extends Fake implements Reference {
  _FakeReference(this._fullPath, this._storage);

  final String _fullPath;
  final _FakeFirebaseStorage _storage;

  @override
  String get fullPath => _fullPath;

  @override
  Reference child(String path) {
    final normalized = _fullPath.isEmpty ? path : '$_fullPath/$path';
    return _FakeReference(normalized, _storage);
  }

  @override
  UploadTask putData(Uint8List data, [SettableMetadata? metadata]) {
    _storage.lastPutPath = _fullPath;
    _storage.lastPutBytes = data;
    _storage.lastPutMetadata = metadata;
    _storage.putDataCallCount++;
    if (_storage.putError != null) {
      return _FakeUploadTask(Future<TaskSnapshot>.error(_storage.putError!));
    }
    return _FakeUploadTask(Future<TaskSnapshot>.value(_FakeTaskSnapshot()));
  }

  @override
  Future<String> getDownloadURL() async {
    if (_storage.downloadUrlError != null) {
      throw _storage.downloadUrlError!;
    }
    return 'https://storage.example/$_fullPath';
  }

  @override
  Future<void> delete() async {
    _storage.deletedPaths.add(_fullPath);
  }
}

class _FakeFirebaseStorage extends Fake implements FirebaseStorage {
  String? lastPutPath;
  Uint8List? lastPutBytes;
  SettableMetadata? lastPutMetadata;
  int putDataCallCount = 0;
  final List<String> deletedPaths = <String>[];
  FirebaseException? putError;
  FirebaseException? downloadUrlError;

  @override
  Reference ref([String? path]) => _FakeReference(path ?? '', this);
}

void main() {
  group('PhotoOptimizationService.optimizeBytes', () {
    test(
      'keeps source bytes unchanged and returns readable JPEG under 5 MB',
      () async {
        final sourceBytes = Uint8List.fromList(
          img.encodeJpg(img.Image(width: 2400, height: 1600)),
        );
        final snapshotCopy = Uint8List.fromList(sourceBytes);

        final optimized = await PhotoOptimizationService.optimizeBytes(
          sourceBytes,
        );

        expect(sourceBytes, orderedEquals(snapshotCopy));
        expect(optimized.length, lessThan(5 * 1024 * 1024));

        final decoded = img.decodeImage(optimized);
        expect(decoded, isNotNull);
        expect(decoded!.width, lessThanOrEqualTo(1920));
        expect(decoded.height, lessThanOrEqualTo(1080));
      },
    );

    test('throws PhotoOptimizationException for unreadable image bytes', () async {
      final invalidBytes = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);

      await expectLater(
        () => PhotoOptimizationService.optimizeBytes(invalidBytes),
        throwsA(isA<PhotoOptimizationException>()),
      );
    });
  });

  group('FirebaseStorageService cross-platform byte uploads', () {
    test('validates photo bytes, MIME types, and 5 MB strict upper bound', () {
      final validBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
      expect(
        FirebaseStorageService.isValidPhotoBytes(
          validBytes,
          contentType: 'image/jpeg',
        ),
        isTrue,
      );
      expect(
        FirebaseStorageService.isValidPhotoBytes(
          validBytes,
          contentType: 'image/png',
        ),
        isTrue,
      );
      expect(
        FirebaseStorageService.isValidPhotoBytes(
          validBytes,
          contentType: 'image/webp',
        ),
        isTrue,
      );
      expect(
        FirebaseStorageService.isValidPhotoBytes(
          Uint8List(0),
          contentType: 'image/jpeg',
        ),
        isFalse,
      );
      expect(
        FirebaseStorageService.isValidPhotoBytes(
          validBytes,
          contentType: 'application/pdf',
        ),
        isFalse,
      );
      expect(
        FirebaseStorageService.isValidPhotoBytes(
          Uint8List(5 * 1024 * 1024),
          contentType: 'image/jpeg',
        ),
        isFalse,
      );
    });

    test(
      'uploadPhotoBytes uses putData with exact path convention and JPEG metadata',
      () async {
        final fakeStorage = _FakeFirebaseStorage();
        final service = FirebaseStorageService.forTesting(fakeStorage);
        final sourceBytes = Uint8List.fromList(
          img.encodeJpg(img.Image(width: 640, height: 480)),
        );
        final optimized = await PhotoOptimizationService.optimizeBytes(
          sourceBytes,
        );

        final result = await service.uploadPhotoBytes(
          bytes: optimized,
          incidentId: 'incident-42',
          reporterUid: 'citizen-uid-7',
          contentType: 'image/jpeg',
        );

        expect(fakeStorage.putDataCallCount, 1);
        expect(fakeStorage.lastPutBytes, same(optimized));
        expect(fakeStorage.lastPutMetadata?.contentType, 'image/jpeg');
        expect(
          fakeStorage.lastPutPath,
          matches(r'^incident_photos/incident-42/citizen-uid-7_\d+\.jpg$'),
        );
        expect(result.storagePath, fakeStorage.lastPutPath);
        expect(
          result.downloadUrl,
          'https://storage.example/${fakeStorage.lastPutPath}',
        );
      },
    );

    test(
      'uploadPhotoBytes cleans up partial object and rethrows on FirebaseException',
      () async {
        final fakeStorage = _FakeFirebaseStorage()
          ..downloadUrlError = FirebaseException(
            plugin: 'firebase_storage',
            code: 'unauthorized',
            message: 'Permission denied',
          );
        final service = FirebaseStorageService.forTesting(fakeStorage);
        final bytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]);

        await expectLater(
          () => service.uploadPhotoBytes(
            bytes: bytes,
            incidentId: 'incident-99',
            reporterUid: 'citizen-uid-9',
          ),
          throwsA(
            isA<FirebaseException>().having(
              (e) => e.code,
              'code',
              'unauthorized',
            ),
          ),
        );

        expect(fakeStorage.deletedPaths, hasLength(1));
        expect(fakeStorage.deletedPaths.single, fakeStorage.lastPutPath);
      },
    );

    test(
      'uploadPhotoBytes rejects unsupported MIME type before calling putData',
      () async {
        final fakeStorage = _FakeFirebaseStorage();
        final service = FirebaseStorageService.forTesting(fakeStorage);
        final bytes = Uint8List.fromList(<int>[1, 2, 3, 4]);

        await expectLater(
          () => service.uploadPhotoBytes(
            bytes: bytes,
            incidentId: 'incident-1',
            reporterUid: 'citizen-1',
            contentType: 'text/plain',
          ),
          throwsStateError,
        );

        expect(fakeStorage.putDataCallCount, 0);
      },
    );

    test(
      'uploadPhotoFromDataUrl decodes in memory and uploads via putData with PNG metadata',
      () async {
        final fakeStorage = _FakeFirebaseStorage();
        final service = FirebaseStorageService.forTesting(fakeStorage);
        final pngBytes = img.encodePng(img.Image(width: 16, height: 16));
        final dataUrl = 'data:image/png;base64,${base64Encode(pngBytes)}';

        final result = await service.uploadPhotoFromDataUrl(
          dataUrl: dataUrl,
          incidentId: 'incident-png',
          reporterUid: 'citizen-web',
        );

        expect(fakeStorage.putDataCallCount, 1);
        expect(fakeStorage.lastPutMetadata?.contentType, 'image/png');
        expect(
          result.storagePath,
          matches(r'^incident_photos/incident-png/citizen-web_\d+\.png$'),
        );
      },
    );

    test('upload results retain both URL and exact Storage path', () {
      const result = PhotoUploadResult(
        downloadUrl: 'https://storage.example/photo',
        storagePath: 'incident_photos/incident-1/citizen-1_file.jpg',
      );

      expect(result.downloadUrl, contains('storage.example'));
      expect(result.storagePath, startsWith('incident_photos/incident-1/'));
    });

    test('citizen photo upload pipeline files do not import dart:io', () {
      const pipelineFiles = <String>[
        'lib/services/photo_optimization_service.dart',
        'lib/services/firebase_storage_service.dart',
        'lib/screens/report/report_screen.dart',
      ];
      for (final path in pipelineFiles) {
        final content = File(path).readAsStringSync();
        expect(
          content,
          isNot(contains("import 'dart:io'")),
          reason: '$path must not depend on dart:io for Flutter Web support',
        );
      }
    });
  });
}
