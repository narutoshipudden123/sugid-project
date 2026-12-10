import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../config/constants.dart';
import '../models/incident_model.dart';
import '../models/user_model.dart';
import '../services/firebase_incident_repository.dart';
import '../services/incident_service.dart';
import '../services/firebase_storage_service.dart';

class IncidentProvider extends ChangeNotifier {
  final IncidentService _incidentService;
  final FirebaseIncidentRepository? _firebaseRepository;
  final FirebaseStorageService? _storageService;
  List<IncidentModel> _incidents = [];
  IncidentModel? _selectedIncident;
  String _selectedCategoryFilter = 'All';
  String _selectedStatusFilter = 'All';
  String _searchQuery = '';
  bool _isSubmitting = false;
  bool _hasLoadedIncidents = true;
  String? _lastAlertMessage;
  String? _errorMessage;
  String? _syncErrorMessage;
  UserModel? _remoteUser;
  StreamSubscription<List<IncidentModel>>? _firebaseSubscription;
  bool _lastSubmissionPhotoCleaned = false;
  bool _lastSubmissionFailureConfirmed = false;

  bool get lastSubmissionPhotoCleaned => _lastSubmissionPhotoCleaned;
  bool get lastSubmissionFailureConfirmed => _lastSubmissionFailureConfirmed;

  IncidentProvider(
    this._incidentService, {
    this._firebaseRepository,
    this._storageService,
  }) {
    _incidents = _firebaseRepository != null
        ? const <IncidentModel>[]
        : _incidentService.allIncidents;
    _incidentService.incidentStream.listen((updatedList) {
      if (_firebaseRepository != null || _remoteUser != null) return;
      _incidents = updatedList;
      _refreshSelectedIncident();
      notifyListeners();
    });
  }

  List<IncidentModel> get allIncidents => _incidents;
  IncidentModel? get selectedIncident => _selectedIncident;
  String get selectedCategoryFilter => _selectedCategoryFilter;
  String get selectedStatusFilter => _selectedStatusFilter;
  String get searchQuery => _searchQuery;
  bool get isSubmitting => _isSubmitting;
  bool get hasLoadedIncidents => _hasLoadedIncidents;
  String? get lastAlertMessage => _lastAlertMessage;
  String? get errorMessage => _errorMessage;
  String? get syncErrorMessage => _syncErrorMessage;
  bool get isFirebaseConfigured => _firebaseRepository != null;
  bool get usesFirebase => _remoteUser != null;

  void setAuthenticatedUser(UserModel? user) {
    final repository = _firebaseRepository;
    final remoteUser = user != null && repository?.isSignedInAs(user) == true
        ? user
        : null;
    if (_remoteUser?.uid == remoteUser?.uid &&
        _remoteUser?.role == remoteUser?.role &&
        _remoteUser?.department == remoteUser?.department) {
      return;
    }
    _remoteUser = remoteUser;
    unawaited(_firebaseSubscription?.cancel());
    _firebaseSubscription = null;
    _errorMessage = null;
    _syncErrorMessage = null;
    if (remoteUser == null) {
      _hasLoadedIncidents = true;
      _selectedIncident = null;
      _incidents = _firebaseRepository != null
          ? const <IncidentModel>[]
          : _incidentService.allIncidents;
      notifyListeners();
      return;
    }

    _incidents = [];
    _hasLoadedIncidents = false;
    notifyListeners();
    _listenToRemoteIncidents(remoteUser, repository!);
  }

  void retryLiveUpdates() {
    final user = _remoteUser;
    final repository = _firebaseRepository;
    if (user == null || repository == null) return;
    unawaited(_firebaseSubscription?.cancel());
    _syncErrorMessage = null;
    notifyListeners();
    _listenToRemoteIncidents(user, repository);
  }

  void _listenToRemoteIncidents(
    UserModel user,
    FirebaseIncidentRepository repository,
  ) {
    _firebaseSubscription = repository
        .watchIncidents(user)
        .listen(
          (incidents) {
            if (_remoteUser?.uid != user.uid ||
                _remoteUser?.role != user.role) {
              return;
            }
            _incidents = incidents;
            _hasLoadedIncidents = true;
            _refreshSelectedIncident();
            _syncErrorMessage = null;
            notifyListeners();
          },
          onError: (Object error, StackTrace stackTrace) {
            if (_remoteUser?.uid != user.uid ||
                _remoteUser?.role != user.role) {
              return;
            }
            _syncErrorMessage = 'Could not load live incidents: $error';
            notifyListeners();
          },
        );
  }

  void _refreshSelectedIncident() {
    if (_selectedIncident == null) return;
    final found = _incidents.where((e) => e.id == _selectedIncident!.id);
    _selectedIncident = found.isNotEmpty ? found.first : null;
  }

  List<IncidentModel> get filteredIncidents {
    return _incidents.where((inc) {
      final matchesCategory =
          _selectedCategoryFilter == 'All' ||
          inc.category == _selectedCategoryFilter;
      final matchesStatus = _selectedStatusFilter == 'All'
          ? true
          : _selectedStatusFilter == 'Active'
          ? (inc.status != AppConstants.statusResolved &&
                inc.status != AppConstants.statusRejected)
          : inc.status == _selectedStatusFilter;
      final matchesSearch =
          _searchQuery.isEmpty ||
          inc.barangay.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          inc.description.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          inc.id.toLowerCase().contains(_searchQuery.toLowerCase());
      return matchesCategory && matchesStatus && matchesSearch;
    }).toList();
  }

  List<IncidentModel> get pendingQueue =>
      _incidents.where((e) => e.status == AppConstants.statusPending).toList();

  List<IncidentModel> get activeOperational => _incidents
      .where(
        (e) =>
            e.status == AppConstants.statusVerified ||
            e.status == AppConstants.statusDispatched ||
            e.status == AppConstants.statusAcknowledged ||
            e.status == AppConstants.statusInProgress,
      )
      .toList();

  List<IncidentModel> userReports(String userId) =>
      _incidents.where((e) => e.reporterId == userId).toList();

  void selectIncident(IncidentModel? incident) {
    _selectedIncident = incident;
    notifyListeners();
  }

  void setCategoryFilter(String category) {
    _selectedCategoryFilter = category;
    notifyListeners();
  }

  void setStatusFilter(String status) {
    _selectedStatusFilter = status;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  Future<IncidentModel?> submitIncident({
    required String reporterId,
    required String reporterName,
    required String reporterPhone,
    required String category,
    required String description,
    required String barangay,
    double? latitude,
    double? longitude,
    bool locationIsKnown = true,
    String? address,
    required String
    photoUrl,
    bool isSevere = false,
    DateTime? incidentTime,
    String? incidentId,
    String? photoStoragePath,
  }) async {
    if (!AppConstants.categories.contains(category)) {
      _errorMessage = 'Choose a valid incident category.';
      notifyListeners();
      return null;
    }
    if (description.trim().length < 10 || description.trim().length > 1000) {
      _errorMessage =
          'Incident descriptions must be between 10 and 1,000 characters.';
      notifyListeners();
      return null;
    }
    if (photoUrl.isEmpty || photoUrl.trim().isEmpty) {
      _errorMessage =
          'Photo evidence is required before submitting an incident.';
      notifyListeners();
      return null;
    }
    if (!locationIsKnown ||
        latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      _errorMessage = 'Select a valid incident location before submitting.';
      notifyListeners();
      return null;
    }

    _isSubmitting = true;
    _lastSubmissionPhotoCleaned = false;
    _lastSubmissionFailureConfirmed = false;
    _errorMessage = null;
    notifyListeners();

    try {
      final remoteUser = _remoteUser;
      final repository = _firebaseRepository;
      late final IncidentModel newIncident;
      if (remoteUser != null && repository != null) {
        newIncident = await repository.submitIncident(
          reporter: remoteUser.copyWith(
            fullName: reporterName,
            phoneNumber: reporterPhone,
          ),
          category: category,
          description: description,
          reporterPhone: reporterPhone,
          barangay: barangay,
          latitude: latitude,
          longitude: longitude,
          locationIsKnown: locationIsKnown,
          address: address ?? barangay,
          photoUrl: photoUrl,
          isSevere: isSevere,
          incidentTime: incidentTime ?? DateTime.now(),
          incidentId: incidentId,
        );
      } else {
        throw StateError(
          'Firebase authentication is required for incident operations.',
        );
      }
      _isSubmitting = false;
      _lastAlertMessage =
          'Emergency report ${newIncident.id} was submitted to Iloilo CDRRMO.';
      notifyListeners();
      return newIncident;
    } catch (error) {
      final confirmedFailure = _isConfirmedSubmissionFailure(error);
      _lastSubmissionFailureConfirmed = confirmedFailure;
      if (photoStoragePath != null && confirmedFailure) {
        try {
          await (_storageService ?? FirebaseStorageService.instance)
              .deletePhoto(storagePath: photoStoragePath);
          _lastSubmissionPhotoCleaned = true;
        } on Object catch (_) {}
      }
      _isSubmitting = false;
      _errorMessage = 'Could not submit this incident: $error';
      notifyListeners();
      return null;
    }
  }

  bool _isConfirmedSubmissionFailure(Object error) {
    if (error is! FirebaseException) return false;
    return const {
      'permission-denied',
      'invalid-argument',
      'failed-precondition',
      'already-exists',
    }.contains(error.code);
  }

  Future<void> verifyIncident(
    String id,
    String priority,
    String dispatcherName, {
    String? notes,
  }) async {
    if (_remoteUser != null) {
      await _firebaseRepository!.verifyIncident(
        incidentId: id,
        priority: priority,
        actorName: dispatcherName,
        note: notes,
      );
      return;
    }
    throw StateError(
      'Firebase authentication is required for incident operations.',
    );
  }

  Future<void> rejectIncident(
    String id,
    String reason,
    String dispatcherName,
  ) async {
    if (_remoteUser != null) {
      await _firebaseRepository!.rejectIncident(
        incidentId: id,
        reason: reason,
        actorName: dispatcherName,
      );
      return;
    }
    throw StateError(
      'Firebase authentication is required for incident operations.',
    );
  }

  Future<void> dispatchAgency(
    String id,
    String agency,
    String unitCode,
    String dispatcherName, {
    String? notes,
    String? priority,
  }) async {
    if (_remoteUser != null) {
      await _firebaseRepository!.dispatchAgency(
        incidentId: id,
        agencyName: agency,
        unitCode: unitCode,
        actorName: dispatcherName,
        note: notes,
        priority: priority,
      );
      return;
    }
    throw StateError(
      'Firebase authentication is required for incident operations.',
    );
  }

  Future<void> updateStatus(
    String id,
    String newStatus,
    String userName, {
    String? notes,
  }) async {
    if (_remoteUser != null) {
      await _firebaseRepository!.updateStatus(
        incidentId: id,
        status: newStatus,
        actorName: userName,
        note: notes,
      );
      return;
    }
    throw StateError(
      'Firebase authentication is required for incident operations.',
    );
  }

  Future<void> mergeDuplicateIncident(
    String primaryId,
    String duplicateId,
    String dispatcherName, {
    String? mergeNote,
  }) async {
    if (_remoteUser != null) {
      throw UnsupportedError(
        'Duplicate merging is not yet available for Firebase-backed incidents.',
      );
    }
    throw StateError(
      'Firebase authentication is required for incident operations.',
    );
  }

  @override
  void dispose() {
    unawaited(_firebaseSubscription?.cancel());
    super.dispose();
  }
}
