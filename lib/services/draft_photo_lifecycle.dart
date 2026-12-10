import 'firebase_storage_service.dart';

enum DraftPhotoState {
  empty,

  draft,

  submitting,

  committed,

  uncertain,
}

class DraftUploadOutcome {
  const DraftUploadOutcome({
    required this.attached,
    required this.previousDeleted,
  });

  final bool attached;
  final bool previousDeleted;
}

typedef DraftPhotoDeleter = Future<void> Function(String storagePath);

class DraftPhotoLifecycle {
  DraftPhotoLifecycle({DraftPhotoDeleter? deletePhoto})
    : _deletePhoto =
          deletePhoto ??
          ((storagePath) => FirebaseStorageService.instance.deletePhoto(
            storagePath: storagePath,
          ));

  final DraftPhotoDeleter _deletePhoto;

  DraftPhotoState _state = DraftPhotoState.empty;
  String? _currentStoragePath;
  String? _incidentId;
  String? _ownerUid;
  bool _isDisposed = false;

  final Set<String> _protectedPaths = <String>{};
  final Set<String> _inFlightDeletes = <String>{};
  final Set<String> _attemptedDeletes = <String>{};

  DraftPhotoState get state => _state;
  String? get currentStoragePath => _currentStoragePath;
  bool get isDisposed => _isDisposed;

  static bool isOwnedDraftPath({
    required String storagePath,
    required String incidentId,
    required String ownerUid,
  }) {
    if (incidentId.isEmpty || ownerUid.isEmpty) return false;
    if (storagePath.contains('..')) return false;
    final segments = storagePath.split('/');
    if (segments.length != 3) return false;
    if (segments[0] != 'incident_photos') return false;
    if (segments[1] != incidentId) return false;
    return segments[2].startsWith('${ownerUid}_') &&
        segments[2].length > ownerUid.length + 1;
  }

  Future<DraftUploadOutcome> onUploadCompleted({
    required String storagePath,
    required String incidentId,
    required String ownerUid,
  }) async {
    if (_isDisposed) {
      await _safeDeleteOnce(
        storagePath,
        incidentId: incidentId,
        ownerUid: ownerUid,
      );
      return const DraftUploadOutcome(attached: false, previousDeleted: true);
    }

    if (_state == DraftPhotoState.committed ||
        _state == DraftPhotoState.submitting) {
      if (storagePath != _currentStoragePath) {
        await _safeDeleteOnce(
          storagePath,
          incidentId: incidentId,
          ownerUid: ownerUid,
        );
      }
      return const DraftUploadOutcome(attached: false, previousDeleted: true);
    }

    final previousPath = _currentStoragePath;
    final previousIncidentId = _incidentId;
    final previousOwnerUid = _ownerUid;

    _currentStoragePath = storagePath;
    _incidentId = incidentId;
    _ownerUid = ownerUid;
    _state = DraftPhotoState.draft;

    var previousDeleted = true;
    if (previousPath != null &&
        previousPath != storagePath &&
        !_protectedPaths.contains(previousPath) &&
        previousIncidentId != null &&
        previousOwnerUid != null) {
      previousDeleted = await _safeDeleteOnce(
        previousPath,
        incidentId: previousIncidentId,
        ownerUid: previousOwnerUid,
      );
    }

    return DraftUploadOutcome(
      attached: true,
      previousDeleted: previousDeleted,
    );
  }

  Future<void> removeCurrentDraft() async {
    if (_state != DraftPhotoState.draft) return;
    final path = _currentStoragePath;
    final incidentId = _incidentId;
    final ownerUid = _ownerUid;
    if (path == null || incidentId == null || ownerUid == null) return;
    if (_protectedPaths.contains(path)) return;
    if (!isOwnedDraftPath(
      storagePath: path,
      incidentId: incidentId,
      ownerUid: ownerUid,
    )) {
      return;
    }

    if (_attemptedDeletes.contains(path) || !_inFlightDeletes.add(path)) {
      return;
    }

    try {
      await _deletePhoto(path);
      _attemptedDeletes.add(path);
      _currentStoragePath = null;
      _state = DraftPhotoState.empty;
    } finally {
      _inFlightDeletes.remove(path);
    }
  }

  bool beginSubmission() {
    if (_state != DraftPhotoState.draft || _currentStoragePath == null) {
      return false;
    }
    _state = DraftPhotoState.submitting;
    return true;
  }

  void markSubmitted() {
    final path = _currentStoragePath;
    if (path != null) {
      _protectedPaths.add(path);
    }
    _state = DraftPhotoState.committed;
  }

  Future<void> markSubmissionFailed({
    required bool confirmedNotPersisted,
    required bool alreadyCleaned,
  }) async {
    if (_state == DraftPhotoState.committed) return;

    final path = _currentStoragePath;
    final incidentId = _incidentId;
    final ownerUid = _ownerUid;

    if (alreadyCleaned) {
      if (path != null) {
        _attemptedDeletes.add(path);
      }
      _currentStoragePath = null;
      _state = DraftPhotoState.empty;
      return;
    }

    if (!confirmedNotPersisted) {
      if (path != null) {
        _protectedPaths.add(path);
      }
      _state = DraftPhotoState.uncertain;
      return;
    }

    if (_isDisposed) {
      _currentStoragePath = null;
      _state = DraftPhotoState.empty;
      if (path != null && incidentId != null && ownerUid != null) {
        await _safeDeleteOnce(
          path,
          incidentId: incidentId,
          ownerUid: ownerUid,
        );
      }
      return;
    }

    if (path != null) {
      _state = DraftPhotoState.draft;
    } else {
      _state = DraftPhotoState.empty;
    }
  }

  Future<void> onDispose() async {
    _isDisposed = true;
    if (_state != DraftPhotoState.draft) return;

    final path = _currentStoragePath;
    final incidentId = _incidentId;
    final ownerUid = _ownerUid;
    if (path == null || incidentId == null || ownerUid == null) return;

    _currentStoragePath = null;
    _state = DraftPhotoState.empty;
    await _safeDeleteOnce(
      path,
      incidentId: incidentId,
      ownerUid: ownerUid,
    );
  }

  Future<bool> _safeDeleteOnce(
    String storagePath, {
    required String incidentId,
    required String ownerUid,
  }) async {
    if (_protectedPaths.contains(storagePath)) return false;
    if (!isOwnedDraftPath(
      storagePath: storagePath,
      incidentId: incidentId,
      ownerUid: ownerUid,
    )) {
      return false;
    }
    if (_attemptedDeletes.contains(storagePath) ||
        !_inFlightDeletes.add(storagePath)) {
      return false;
    }

    try {
      await _deletePhoto(storagePath);
      _attemptedDeletes.add(storagePath);
      return true;
    } on Object {
      _attemptedDeletes.add(storagePath);
      return false;
    } finally {
      _inFlightDeletes.remove(storagePath);
    }
  }
}
