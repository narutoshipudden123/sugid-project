import 'dart:convert';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

class FirebaseStorageService {
  FirebaseStorageService._({FirebaseStorage? storage})
      : _storageOverride = storage;

  @visibleForTesting
  factory FirebaseStorageService.forTesting(FirebaseStorage storage) =>
      FirebaseStorageService._(storage: storage);

  static final FirebaseStorageService instance = FirebaseStorageService._();

  final FirebaseStorage? _storageOverride;
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  Reference referenceForPath(String storagePath) {
    if (!storagePath.startsWith('incident_photos/')) {
      throw ArgumentError.value(storagePath, 'storagePath');
    }
    return _storage.ref().child(storagePath);
  }

  static String? _normalizeContentType(String contentType) {
    switch (contentType.trim().toLowerCase()) {
      case 'image/jpeg':
      case 'image/jpg':
        return 'image/jpeg';
      case 'image/png':
        return 'image/png';
      case 'image/webp':
        return 'image/webp';
      default:
        return null;
    }
  }

  static bool isValidPhotoBytes(
    Uint8List bytes, {
    String contentType = 'image/jpeg',
    double maxSizeMB = 5.0,
  }) {
    if (bytes.isEmpty) {
      return false;
    }
    if (_normalizeContentType(contentType) == null) {
      return false;
    }
    if (bytes.length >= maxSizeMB * 1024 * 1024) {
      return false;
    }
    return true;
  }

  Reference _ref({
    required String incidentId,
    required String reporterUid,
    String? fileName,
    String extension = 'jpg',
  }) {
    final name =
        fileName ??
        '${reporterUid}_${DateTime.now().microsecondsSinceEpoch}.$extension';
    return _storage.ref().child('incident_photos/$incidentId/$name');
  }

  Future<PhotoUploadResult> uploadPhotoBytes({
    required Uint8List bytes,
    required String incidentId,
    required String reporterUid,
    String contentType = 'image/jpeg',
  }) async {
    final normalizedContentType = _normalizeContentType(contentType);
    if (normalizedContentType == null ||
        !isValidPhotoBytes(bytes, contentType: normalizedContentType)) {
      throw StateError('Invalid photo: must be JPG, PNG, or WEBP under 5MB.');
    }

    final ref = _ref(
      incidentId: incidentId,
      reporterUid: reporterUid,
      extension: _extensionForContentType(normalizedContentType),
    );

    try {
      await ref.putData(
        bytes,
        SettableMetadata(contentType: normalizedContentType),
      );
      final downloadUrl = await ref.getDownloadURL();
      return PhotoUploadResult(
        downloadUrl: downloadUrl,
        storagePath: ref.fullPath,
      );
    } on FirebaseException catch (_) {
      try {
        await ref.delete();
      } catch (_) {}
      rethrow;
    }
  }

  Future<PhotoUploadResult> uploadPhotoFromDataUrl({
    required String dataUrl,
    required String incidentId,
    required String reporterUid,
  }) async {
    final bytes = _decodeDataUrl(dataUrl);
    final contentType = _contentTypeFromDataUrl(dataUrl);
    return uploadPhotoBytes(
      bytes: bytes,
      incidentId: incidentId,
      reporterUid: reporterUid,
      contentType: contentType,
    );
  }

  Future<void> deletePhoto({required String storagePath}) async {
    await referenceForPath(storagePath).delete();
  }

  Future<String?> getPhotoUrl({required String storagePath}) async {
    final ref = referenceForPath(storagePath);
    try {
      return await ref.getDownloadURL();
    } on FirebaseException {
      return null;
    }
  }

  Future<bool> photoExists({required String storagePath}) async {
    final ref = referenceForPath(storagePath);
    try {
      await ref.getDownloadURL();
      return true;
    } on FirebaseException {
      return false;
    }
  }

  Future<void> cleanupOrphanedPhotos({
    required String incidentId,
    required Set<String> existingReporterUids,
  }) async {
    final ref = _storage.ref().child('incident_photos/$incidentId');
    final listResult = await ref.listAll();
    for (final item in listResult.items) {
      final uid = item.name.split('/').last.split('_').first;
      if (!existingReporterUids.contains(uid)) {
        await item.delete();
      }
    }
  }

  Uint8List _decodeDataUrl(String dataUrl) {
    final base64Part = dataUrl.split(',').last;
    return base64Decode(base64Part);
  }

  String _contentTypeFromDataUrl(String dataUrl) {
    final match = RegExp(
      r'^data:(image/[a-zA-Z0-9.+-]+);base64,',
      caseSensitive: false,
    ).firstMatch(dataUrl.trim());
    return match?.group(1)?.toLowerCase() ?? 'image/jpeg';
  }

  String _extensionForContentType(String contentType) {
    switch (contentType) {
      case 'image/png':
        return 'png';
      case 'image/webp':
        return 'webp';
      case 'image/jpeg':
      default:
        return 'jpg';
    }
  }
}

class PhotoUploadResult {
  const PhotoUploadResult({
    required this.downloadUrl,
    required this.storagePath,
  });

  final String downloadUrl;
  final String storagePath;
}
