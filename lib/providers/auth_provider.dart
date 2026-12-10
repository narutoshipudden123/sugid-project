import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../config/constants.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/firebase_citizen_auth_service.dart';
import '../services/firebase_staff_auth_service.dart';
import '../services/staff_login_rate_limiter.dart';

enum AuthRestorationState {
  restoring,
  ready,
  transientError,
}

class AuthProvider extends ChangeNotifier {
  final AuthService _authService;
  final FirebaseCitizenAuthService? _firebaseCitizenAuthService;
  final FirebaseStaffAuthService? _firebaseStaffAuthService;
  final StaffLoginRateLimiter _staffLoginRateLimiter;
  StreamSubscription<UserModel?>? _authServiceSubscription;
  UserModel? _currentUser;
  int _activeAuthOperations = 0;
  bool _staffLoginInFlight = false;
  bool _isSavingProfile = false;
  String? _errorMessage;
  AuthRestorationState _restorationState = AuthRestorationState.ready;
  int _sessionGeneration = 0;

  static const Set<String> _terminalRestorationErrorCodes = <String>{
    'user-disabled',
    'user-token-expired',
    'user-not-found',
    'invalid-user-token',
    'agency-claim-required',
    'staff-role-not-authorized',
  };

  static const Set<String> _postAuthRejectedCodes = <String>{
    'staff-role-not-authorized',
    'agency-claim-required',
    'citizen-role-not-authorized',
    'phone-verification-required',
    'citizen-profile-unavailable',
    'phone-profile-mismatch',
  };

  AuthProvider(
    this._authService, {
    this._firebaseCitizenAuthService,
    this._firebaseStaffAuthService,
    DateTime Function()? clock,
  }) : _staffLoginRateLimiter = StaffLoginRateLimiter(clock: clock) {
    _currentUser = _authService.currentUser;
    _authServiceSubscription = _authService.authStateChanges.listen((user) {
      _currentUser = user;
      notifyListeners();
    });
    if (_firebaseCitizenAuthService != null ||
        _firebaseStaffAuthService != null) {
      _restorationState = AuthRestorationState.restoring;
      unawaited(_restoreFirebaseSession());
    }
  }

  UserModel? get currentUser => _currentUser;
  bool get isAuthenticated => _currentUser != null;
  bool get isLoading => _activeAuthOperations > 0;
  bool get isSavingProfile => _isSavingProfile;
  String? get errorMessage => _errorMessage;
  AuthRestorationState get restorationState => _restorationState;
  bool get isRestoring => _restorationState == AuthRestorationState.restoring;
  bool get hasTransientRestorationError =>
      _restorationState == AuthRestorationState.transientError;

  @visibleForTesting
  StaffLoginRateLimiter get staffLoginRateLimiter => _staffLoginRateLimiter;

  String? get _currentFirebaseUid =>
      _firebaseStaffAuthService?.currentUid ??
      _firebaseCitizenAuthService?.currentUid;

  bool _isTerminalRestorationError(Object error) {
    return error is FirebaseAuthException &&
        _terminalRestorationErrorCodes.contains(error.code);
  }

  bool _isPostAuthRejectedError(Object error) {
    return error is FirebaseAuthException &&
        _postAuthRejectedCodes.contains(error.code);
  }

  Future<void> _safeSignOutStaff({String? expectedUid}) async {
    final service = _firebaseStaffAuthService;
    if (service == null) return;
    try {
      await service.signOut(expectedUid: expectedUid);
    } catch (_) {
    }
  }

  Future<void> _safeSignOutCitizen({String? expectedUid}) async {
    final service = _firebaseCitizenAuthService;
    if (service == null) return;
    try {
      await service.signOut(expectedUid: expectedUid);
    } catch (_) {
    }
  }

  String? get userRole => _currentUser?.role;
  bool get isCitizen => _currentUser?.isCitizen ?? false;
  bool get isDispatcher => _currentUser?.isDispatcher ?? false;
  bool get isAdmin => _currentUser?.isAdmin ?? false;
  bool get isAgency => _currentUser?.isAgency ?? false;

  @override
  void dispose() {
    unawaited(_authServiceSubscription?.cancel());
    super.dispose();
  }

  Future<void> _restoreFirebaseSession({bool notifyOnStart = false}) async {
    final generation = ++_sessionGeneration;
    final restoringUid = _currentFirebaseUid;
    _restorationState = AuthRestorationState.restoring;
    if (notifyOnStart) {
      _errorMessage = null;
      notifyListeners();
    }

    UserModel? staffUser;
    UserModel? citizenUser;
    var hadTransientError = false;

    if (_firebaseStaffAuthService != null) {
      try {
        staffUser = await _firebaseStaffAuthService.restoreSession(
          forceRefresh: true,
        );
      } catch (error) {
        if (generation != _sessionGeneration) return;
        if (_isTerminalRestorationError(error)) {
          await _safeSignOutStaff(expectedUid: restoringUid);
          if (generation != _sessionGeneration) return;
          _errorMessage = _friendlyFirebaseError(error);
          _restorationState = AuthRestorationState.ready;
          _currentUser = null;
          _authService.setCurrentUser(null);
          notifyListeners();
          return;
        }
        hadTransientError = true;
        _errorMessage = _friendlyFirebaseError(error);
      }
      if (generation != _sessionGeneration) return;
    }

    if (staffUser == null && _firebaseCitizenAuthService != null) {
      try {
        citizenUser = await _firebaseCitizenAuthService.restoreSession();
      } catch (error) {
        if (generation != _sessionGeneration) return;
        if (_isTerminalRestorationError(error)) {
          await _safeSignOutCitizen(expectedUid: restoringUid);
          if (generation != _sessionGeneration) return;
          _errorMessage = _friendlyFirebaseError(error);
          _restorationState = AuthRestorationState.ready;
          _currentUser = null;
          _authService.setCurrentUser(null);
          notifyListeners();
          return;
        }
        hadTransientError = true;
        _errorMessage = _friendlyFirebaseError(error);
      }
      if (generation != _sessionGeneration) return;
    }

    if (staffUser != null) {
      final hasInvalidAgencyClaim =
          staffUser.isAgency &&
          !AppConstants.isCanonicalAgency(staffUser.department);
      if (((staffUser.isDispatcher ||
                  staffUser.isAdmin ||
                  staffUser.isAgency) &&
              staffUser.isActive != true) ||
          hasInvalidAgencyClaim) {
        if (_firebaseStaffAuthService != null) {
          await _firebaseStaffAuthService.signOut(expectedUid: staffUser.uid);
        }
        if (generation != _sessionGeneration) return;
        _restorationState = AuthRestorationState.ready;
        _currentUser = null;
        _authService.setCurrentUser(null);
        notifyListeners();
        return;
      }
      _errorMessage = null;
      _restorationState = AuthRestorationState.ready;
      _currentUser = staffUser;
      _authService.setCurrentUser(staffUser);
      notifyListeners();
      return;
    }

    if (citizenUser != null) {
      _errorMessage = null;
      _restorationState = AuthRestorationState.ready;
      _currentUser = citizenUser;
      _authService.setCurrentUser(citizenUser);
      notifyListeners();
      return;
    }

    _restorationState = hadTransientError
        ? AuthRestorationState.transientError
        : AuthRestorationState.ready;
    if (!hadTransientError) {
      _errorMessage = null;
    }
    _currentUser = null;
    _authService.setCurrentUser(null);
    notifyListeners();
  }

  Future<void> retrySessionRestoration() async {
    if (_firebaseCitizenAuthService == null &&
        _firebaseStaffAuthService == null) {
      _restorationState = AuthRestorationState.ready;
      notifyListeners();
      return;
    }
    await _restoreFirebaseSession(notifyOnStart: true);
  }

  @visibleForTesting
  Future<void> restoreSessionForTesting() async {
    await _restoreFirebaseSession();
  }

  bool get hasInstantCitizenPhoneVerification =>
      _firebaseCitizenAuthService?.hasInstantVerification ?? false;

  Future<bool> sendCitizenPhoneVerification(String phoneNumber) async {
    final service = _requireFirebaseCitizenAuthService();
    return _performFirebaseAction(
      () => service.sendPhoneVerification(phoneNumber),
    );
  }

  Future<bool> verifyCitizenPhoneForSignUp({
    required String phoneNumber,
    required String verificationCode,
  }) {
    final service = _requireFirebaseCitizenAuthService();
    return _performFirebaseAction(
      () => service.verifyPhoneForSignUp(
        rawPhoneNumber: phoneNumber,
        verificationCode: verificationCode,
      ),
    );
  }

  Future<bool> completeCitizenSignUp({
    required String fullName,
    required String barangay,
    required String password,
  }) async {
    final service = _requireFirebaseCitizenAuthService();
    return _performFirebaseAction(() async {
      await service.completeCitizenSignUp(
        fullName: fullName,
        barangay: barangay,
        password: password,
      );
      _sessionGeneration++;
      _restorationState = AuthRestorationState.ready;
      _currentUser = null;
      _authService.setCurrentUser(null);
    });
  }

  Future<bool> loginCitizenWithPhonePassword({
    required String phoneNumber,
    required String password,
  }) async {
    final service = _requireFirebaseCitizenAuthService();
    final generation = ++_sessionGeneration;
    final previousFirebaseUid =
        (_currentUser != null ||
            _restorationState == AuthRestorationState.restoring)
        ? service.currentUid
        : null;
    return _performFirebaseAction(
      () async {
        try {
          final user = await service.signInWithPhoneAndPassword(
            rawPhoneNumber: phoneNumber,
            password: password,
          );
          if (generation != _sessionGeneration) {
            await service.signOut(expectedUid: user.uid);
            throw StateError('Sign-in was superseded by another auth action.');
          }
          _restorationState = AuthRestorationState.ready;
          _currentUser = user;
          _authService.setCurrentUser(user);
        } catch (error) {
          if (generation == _sessionGeneration) {
            final firebaseSessionLost =
                previousFirebaseUid != null && service.currentUid == null;
            if (_currentUser != null &&
                (_isPostAuthRejectedError(error) || firebaseSessionLost)) {
              _currentUser = null;
              _authService.setCurrentUser(null);
            }
            if (_restorationState == AuthRestorationState.restoring) {
              _restorationState = service.currentUid != null
                  ? AuthRestorationState.transientError
                  : AuthRestorationState.ready;
            }
          }
          rethrow;
        }
      },
      shouldPublishError: () => generation == _sessionGeneration,
    );
  }

  Future<bool> sendCitizenPasswordResetCode(String phoneNumber) async {
    final service = _requireFirebaseCitizenAuthService();
    return _performFirebaseAction(
      () => service.sendPasswordResetCode(phoneNumber),
    );
  }

  Future<bool> verifyCitizenPhoneForPasswordReset({
    required String phoneNumber,
    required String verificationCode,
  }) {
    final service = _requireFirebaseCitizenAuthService();
    return _performFirebaseAction(
      () => service.verifyPhoneForPasswordReset(
        rawPhoneNumber: phoneNumber,
        verificationCode: verificationCode,
      ),
    );
  }

  Future<bool> completeCitizenPasswordReset({
    required String newPassword,
  }) async {
    final service = _requireFirebaseCitizenAuthService();
    return _performFirebaseAction(() async {
      await service.completeCitizenPasswordReset(newPassword: newPassword);
      _sessionGeneration++;
      _restorationState = AuthRestorationState.ready;
      _currentUser = null;
      _authService.setCurrentUser(null);
    });
  }

  Future<void> cancelCitizenPasswordReset() async {
    final service = _firebaseCitizenAuthService;
    if (service != null) {
      await service.cancelCitizenPasswordReset();
    }
  }

  Future<void> cancelCitizenSignUp() async {
    final service = _firebaseCitizenAuthService;
    if (service != null) {
      await service.cancelCitizenSignUp();
    }
  }

  Future<void> cancelCitizenOtpSession() async {
    final service = _firebaseCitizenAuthService;
    if (service != null) {
      await service.cancelCitizenSignUp();
      await service.cancelCitizenPasswordReset();
    }
  }

  Future<bool> updateCitizenProfile({
    required String fullName,
    required String barangay,
    String? emergencyContactName,
    String? emergencyContactPhone,
  }) async {
    if (_isSavingProfile) {
      return false;
    }
    final activeUser = _currentUser;
    if (activeUser == null || !activeUser.isCitizen || !activeUser.isActive) {
      _errorMessage =
          'Sign in with an active citizen account to update your profile.';
      notifyListeners();
      return false;
    }
    final generation = _sessionGeneration;
    final expectedUid = activeUser.uid;
    _isSavingProfile = true;
    return _performFirebaseAction(
      () async {
        try {
          final service = _requireFirebaseCitizenAuthService();
          final updatedUser = await service.updateCitizenProfile(
            currentUser: activeUser,
            fullName: fullName,
            barangay: barangay,
            emergencyContactName: emergencyContactName,
            emergencyContactPhone: emergencyContactPhone,
          );
          if (generation != _sessionGeneration ||
              _currentUser?.uid != expectedUid) {
            throw StateError(
              'Your session changed before the profile update completed.',
            );
          }
          _currentUser = updatedUser;
          _authService.setCurrentUser(updatedUser);
        } finally {
          _isSavingProfile = false;
        }
      },
      shouldPublishError: () =>
          generation == _sessionGeneration &&
          _currentUser?.uid == expectedUid,
    );
  }

  FirebaseCitizenAuthService _requireFirebaseCitizenAuthService() {
    final service = _firebaseCitizenAuthService;
    if (service == null) {
      throw StateError('Firebase citizen authentication is not configured.');
    }
    return service;
  }

  Future<bool> loginStaffRbac({
    required String emailOrBadge,
    required String password,
    required String agency,
    required String role,
  }) async {
    final normalizedEmail = StaffLoginRateLimiter.normalizeIdentifier(
      emailOrBadge,
    );
    final activeCooldown = _staffLoginRateLimiter.remainingCooldownSeconds(
      normalizedEmail,
    );
    if (activeCooldown > 0) {
      _errorMessage =
          'Too many failed sign-in attempts. Try again in $activeCooldown seconds.';
      notifyListeners();
      return false;
    }

    if (_staffLoginInFlight) {
      _errorMessage = 'A staff sign-in request is already in progress.';
      notifyListeners();
      return false;
    }

    final generation = ++_sessionGeneration;
    final service = _firebaseStaffAuthService;
    final previousFirebaseUid =
        (_currentUser != null ||
            _restorationState == AuthRestorationState.restoring)
        ? service?.currentUid
        : null;
    _staffLoginInFlight = true;
    _activeAuthOperations++;
    _errorMessage = null;
    notifyListeners();

    try {
      if (service == null) {
        throw StateError('Firebase staff authentication is not configured.');
      }
      final authenticatedUser = await service.signIn(
        email: emailOrBadge,
        password: password,
      );
      if (generation != _sessionGeneration) {
        await service.signOut(expectedUid: authenticatedUser.uid);
        return false;
      }

      if (role != 'staff' && authenticatedUser.role != role) {
        await service.signOut(expectedUid: authenticatedUser.uid);
        if (generation == _sessionGeneration) {
          _restorationState = AuthRestorationState.ready;
          _currentUser = null;
          _authService.setCurrentUser(null);
        }
        throw const FormatException(
          'This account is not authorized for the selected staff role.',
        );
      }

      if (authenticatedUser.isAgency) {
        final userAgency = authenticatedUser.department;
        if (!AppConstants.isCanonicalAgency(userAgency)) {
          await service.signOut(expectedUid: authenticatedUser.uid);
          if (generation == _sessionGeneration) {
            _restorationState = AuthRestorationState.ready;
            _currentUser = null;
            _authService.setCurrentUser(null);
          }
          throw const FormatException(
            'This account is not authorized for a recognized SUGID agency.',
          );
        }
        if (agency.isNotEmpty && userAgency != agency) {
          await service.signOut(expectedUid: authenticatedUser.uid);
          if (generation == _sessionGeneration) {
            _restorationState = AuthRestorationState.ready;
            _currentUser = null;
            _authService.setCurrentUser(null);
          }
          throw const FormatException(
            'This account is not authorized for the selected agency portal.',
          );
        }
      }

      if (authenticatedUser.isActive != true) {
        await service.signOut(expectedUid: authenticatedUser.uid);
        if (generation == _sessionGeneration) {
          _restorationState = AuthRestorationState.ready;
          _currentUser = null;
          _authService.setCurrentUser(null);
        }
        throw const FormatException(
          'This staff account is deactivated. Contact the SUGID administrator.',
        );
      }

      if (generation != _sessionGeneration) {
        await service.signOut(expectedUid: authenticatedUser.uid);
        return false;
      }

      _restorationState = AuthRestorationState.ready;
      _currentUser = authenticatedUser;
      _authService.setCurrentUser(authenticatedUser);

      _staffLoginRateLimiter.recordSuccess(normalizedEmail);
      return true;
    } catch (e) {
      if (generation == _sessionGeneration) {
        final firebaseSessionLost =
            previousFirebaseUid != null && service?.currentUid == null;
        if (_currentUser != null &&
            (_isPostAuthRejectedError(e) || firebaseSessionLost)) {
          _currentUser = null;
          _authService.setCurrentUser(null);
        }
        if (_restorationState == AuthRestorationState.restoring) {
          _restorationState = (service?.currentUid != null)
              ? AuthRestorationState.transientError
              : AuthRestorationState.ready;
        }

        final cooldownSeconds = _staffLoginRateLimiter.recordFailure(
          normalizedEmail,
        );
        if (cooldownSeconds > 0) {
          _errorMessage =
              'Too many failed sign-in attempts. Try again in $cooldownSeconds seconds.';
        } else {
          _errorMessage = _friendlyFirebaseError(e);
        }
      }
      return false;
    } finally {
      _staffLoginInFlight = false;
      if (_activeAuthOperations > 0) {
        _activeAuthOperations--;
      }
      notifyListeners();
    }
  }

  Future<void> logout() async {
    final wasRestoring = _restorationState == AuthRestorationState.restoring;
    _sessionGeneration++;
    Object? firstError;
    StackTrace? firstStack;
    var firebaseSignedOut = false;

    if (_firebaseStaffAuthService != null) {
      try {
        await _firebaseStaffAuthService.signOut();
        firebaseSignedOut = true;
      } catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      }
    }
    if (_firebaseCitizenAuthService != null) {
      try {
        await _firebaseCitizenAuthService.signOut();
        firebaseSignedOut = true;
      } catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      }
    }

    final hasFirebaseServices =
        _firebaseStaffAuthService != null ||
        _firebaseCitizenAuthService != null;

    if (!hasFirebaseServices || firebaseSignedOut) {
      try {
        await _authService.signOut();
      } catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      }
      _currentUser = null;
      _errorMessage = null;
      _restorationState = AuthRestorationState.ready;
      notifyListeners();
    } else if (wasRestoring) {
      _restorationState = AuthRestorationState.transientError;
      _errorMessage = _friendlyFirebaseError(firstError!);
      notifyListeners();
    }

    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }

  Future<bool> _performFirebaseAction(
    Future<void> Function() action, {
    bool Function()? shouldPublishError,
  }) async {
    _activeAuthOperations++;
    _errorMessage = null;
    notifyListeners();
    try {
      await action();
      return true;
    } catch (error) {
      if (shouldPublishError == null || shouldPublishError()) {
        _errorMessage = _friendlyFirebaseError(error);
      }
      return false;
    } finally {
      if (_activeAuthOperations > 0) {
        _activeAuthOperations--;
      }
      notifyListeners();
    }
  }

  String _friendlyFirebaseError(Object error) {
    if (error is FirebaseAuthException) {
      if (error.message?.toUpperCase().contains('BILLING_NOT_ENABLED') ??
          false) {
        return 'SMS verification is unavailable because Firebase project billing is not enabled. Use Firebase test phone numbers for development.';
      }
      return switch (error.code) {
        'invalid-verification-code' =>
          'That verification code is incorrect. Check it and try again.',
        'code-expired' || 'session-expired' =>
          'That verification code expired. Request a new one.',
        'too-many-requests' =>
          'Too many attempts. Please wait before trying again.',
        'network-request-failed' =>
          'Could not connect. Check your internet connection and try again.',
        'operation-not-allowed' => 'Firebase rejected this authentication operation. Check the provider settings and Firebase project configuration.',
        'email-already-in-use' ||
        'credential-already-in-use' ||
        'account-already-exists' =>
          error.message ??
              'This phone number is already registered. Sign in or reset your password.',
        'user-disabled' =>
          'This account has been disabled. Contact support.',
        'user-token-expired' || 'invalid-user-token' =>
          'Your session has expired. Please sign in again.',
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' =>
          'Incorrect sign-in credentials. Check your details and try again.',
        'weak-password' => 'Password is too weak. Use at least 8 characters.',
        _ =>
          _safeFirebaseMessage(error.message) ??
              'Authentication failed (${error.code}).',
      };
    }
    if (error is FirebaseException) {
      return _safeFirebaseMessage(error.message) ??
          'Firebase request failed (${error.code}).';
    }
    if (error is FormatException) return error.message;
    if (error is StateError) return error.message;
    return error.toString().replaceFirst('Exception: ', '');
  }

  String? _safeFirebaseMessage(String? message) {
    if (message == null || message.trim().isEmpty) return null;
    final lower = message.toLowerCase();
    if (lower.contains('@auth.sugid.ph') ||
        lower.contains('@login.sugid.invalid')) {
      return null;
    }
    return message;
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
