import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/user_model.dart';
import '../utils/security_validators.dart';
import 'phone_number_utils.dart';

enum _OtpFlowKind { signUp, passwordReset }

class FirebaseCitizenAuthService {
  FirebaseCitizenAuthService({
    required this._auth,
    required this._firestore,
    this._isWebOverride,
  });

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final bool? _isWebOverride;

  ConfirmationResult? _confirmationResult;
  String? _verificationId;
  int? _resendToken;
  PhoneAuthCredential? _autoPhoneCredential;
  String? _pendingPhoneNumber;
  _OtpFlowKind? _pendingOtpKind;
  Completer<void>? _activeVerifyCompleter;
  String? _verifiedSignUpPhoneNumber;
  String? _verifiedResetPhoneNumber;

  int _otpFlowGeneration = 0;
  String? _temporaryOtpUid;
  _OtpFlowKind? _temporaryOtpKind;
  Future<void>? _pendingSignOut;
  String? _activeLoginUid;

  int _otpRequestCount = 0;
  DateTime? _otpLastRequestTime;
  DateTime? _otpWindowStart;

  bool get _isWeb => _isWebOverride ?? kIsWeb;
  bool get hasInstantVerification => _autoPhoneCredential != null;
  String? get currentUid => _auth.currentUser?.uid;

  static String syntheticEmailForPhone(String rawPhoneNumber) {
    final phoneNumber = PhoneNumberUtils.normalizePhMobile(rawPhoneNumber);
    if (phoneNumber == null) {
      throw const FormatException(
        'Enter a valid Philippine mobile number, such as 0917 123 4567.',
      );
    }
    final digits = phoneNumber.replaceAll(RegExp(r'\D'), '');
    return '$digits@auth.sugid.ph';
  }

  static String legacySyntheticEmailForPhone(String rawPhoneNumber) {
    final phoneNumber = PhoneNumberUtils.normalizePhMobile(rawPhoneNumber);
    if (phoneNumber == null) {
      throw const FormatException(
        'Enter a valid Philippine mobile number, such as 0917 123 4567.',
      );
    }
    final digits = phoneNumber.replaceAll(RegExp(r'\D'), '');
    return 'citizen.$digits@login.sugid.invalid';
  }

  static bool _isInternalSyntheticEmail(String email) {
    final normalized = email.trim().toLowerCase();
    return normalized.endsWith('@auth.sugid.ph') ||
        normalized.endsWith('@login.sugid.invalid');
  }

  static const int maxProfileNameLength = 120;
  static const int maxProfileBarangayLength = 120;
  static const int maxEmergencyContactPhoneLength = 40;

  static String _visibleCitizenEmail(dynamic storedEmail) {
    if (storedEmail is! String) return '';
    final trimmed = storedEmail.trim();
    if (trimmed.isEmpty || _isInternalSyntheticEmail(trimmed)) {
      return '';
    }
    return trimmed;
  }

  static String? _optionalProfileString(dynamic raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String validateProfileFullName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Full name cannot be empty.');
    }
    if (trimmed.length > maxProfileNameLength) {
      throw const FormatException(
        'Full name must not exceed $maxProfileNameLength characters.',
      );
    }
    final result = SecurityValidators.validateName(trimmed);
    if (!result.isValid) {
      throw FormatException(result.firstError);
    }
    return result.sanitized;
  }

  static String validateProfileBarangay(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Please select your barangay.');
    }
    if (trimmed.length > maxProfileBarangayLength) {
      throw const FormatException(
        'Barangay must not exceed $maxProfileBarangayLength characters.',
      );
    }
    final result = SecurityValidators.validateInput(
      input: trimmed,
      fieldName: 'Barangay',
      maxLength: maxProfileBarangayLength,
    );
    if (!result.isValid) {
      throw FormatException(result.firstError);
    }
    return result.sanitized;
  }

  static String? validateOptionalEmergencyContactName(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > maxProfileNameLength) {
      throw const FormatException(
        'Emergency contact name must not exceed $maxProfileNameLength characters.',
      );
    }
    final result = SecurityValidators.validateInput(
      input: trimmed,
      fieldName: 'Emergency contact name',
      maxLength: maxProfileNameLength,
    );
    if (!result.isValid) {
      throw FormatException(result.firstError);
    }
    return result.sanitized;
  }

  static String? validateAndNormalizeEmergencyContactPhone(String? raw) {
    if (raw == null) return null;
    final collapsed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (collapsed.isEmpty) return null;
    if (collapsed.length > maxEmergencyContactPhoneLength) {
      throw const FormatException(
        'Emergency contact phone must not exceed $maxEmergencyContactPhoneLength characters.',
      );
    }
    if (!RegExp(r'^\+?[0-9\s\-()]+$').hasMatch(collapsed) ||
        !RegExp(r'^[^()]*(\(\d+\)[^()]*)?$').hasMatch(collapsed)) {
      throw const FormatException(
        'Enter a valid Philippine mobile number (e.g. 0917 123 4567) or landline (e.g. (033) 337-3011).',
      );
    }

    final normalizedMobile = PhoneNumberUtils.normalizePhMobile(collapsed);
    if (normalizedMobile != null) {
      return normalizedMobile;
    }

    final digits = collapsed.replaceAll(RegExp(r'\D'), '');
    final isLocalLandline =
        !collapsed.startsWith('+') && RegExp(r'^[2-8]\d{6,7}$').hasMatch(digits);
    final isNationalLandline =
        !collapsed.startsWith('+') &&
        (RegExp(r'^02\d{8}$').hasMatch(digits) ||
            RegExp(r'^0[3-8]\d\d{7}$').hasMatch(digits));
    final isInternationalLandline =
        RegExp(r'^632\d{8}$').hasMatch(digits) ||
        RegExp(r'^63[3-8]\d\d{7}$').hasMatch(digits);

    if (isLocalLandline || isNationalLandline || isInternationalLandline) {
      return collapsed;
    }

    throw const FormatException(
      'Enter a valid Philippine mobile number (e.g. 0917 123 4567) or landline (e.g. (033) 337-3011).',
    );
  }

  Future<void> _awaitPendingSignOut() async {
    while (_pendingSignOut != null) {
      final pending = _pendingSignOut!;
      try {
        await pending;
      } catch (_) {
      }
      if (identical(_pendingSignOut, pending)) {
        _pendingSignOut = null;
      }
    }
  }

  Future<void> _scheduleSignOutForUid(String? expectedUid) {
    if (expectedUid == null) {
      return Future<void>.value();
    }
    final prior = _pendingSignOut;
    late final Future<void> next;
    next = () async {
      if (prior != null) {
        try {
          await prior;
        } catch (_) {}
      }
      if (_auth.currentUser?.uid == expectedUid &&
          expectedUid != _activeLoginUid) {
        await _auth.signOut();
      }
    }();
    _pendingSignOut = next;
    return next.whenComplete(() {
      if (identical(_pendingSignOut, next)) {
        _pendingSignOut = null;
      }
    });
  }

  void _ensureNoPreExistingSession({required _OtpFlowKind kind}) {
    final existingUser = _auth.currentUser;
    if (existingUser == null) return;
    final ownedBySameFlow =
        _temporaryOtpUid != null &&
        _temporaryOtpKind == kind &&
        existingUser.uid == _temporaryOtpUid;
    if (ownedBySameFlow) return;
    final action = kind == _OtpFlowKind.signUp
        ? 'creating a new citizen account'
        : 'resetting a password';
    throw StateError('Sign out of your current account before $action.');
  }

  Future<void> sendPhoneVerification(String rawPhoneNumber) async {
    await _sendPhoneOtp(
      rawPhoneNumber: rawPhoneNumber,
      kind: _OtpFlowKind.signUp,
    );
  }

  Future<void> _sendPhoneOtp({
    required String rawPhoneNumber,
    required _OtpFlowKind kind,
  }) async {
    final phoneNumber = PhoneNumberUtils.normalizePhMobile(rawPhoneNumber);
    if (phoneNumber == null) {
      throw const FormatException(
        'Enter a valid Philippine mobile number, such as 0917 123 4567.',
      );
    }

    if (_pendingSignOut != null) {
      await _awaitPendingSignOut();
    }
    _ensureNoPreExistingSession(kind: kind);
    _activeLoginUid = null;

    final now = DateTime.now();
    if (_otpLastRequestTime != null) {
      final cooldown = _otpLastRequestTime!.add(const Duration(seconds: 30));
      if (now.isBefore(cooldown)) {
        final remaining = cooldown.difference(now).inSeconds.clamp(1, 30);
        throw StateError(
          'Too many OTP requests. Try again in $remaining seconds.',
        );
      }
    }

    if (_otpWindowStart == null ||
        now.difference(_otpWindowStart!).inMinutes >= 5) {
      _otpWindowStart = now;
      _otpRequestCount = 0;
    }

    if (_otpRequestCount >= 3) {
      throw StateError(
        'Too many OTP requests. Please wait 5 minutes before requesting another.',
      );
    }

    if (_temporaryOtpUid != null && _temporaryOtpKind == kind) {
      final priorTempUid = _temporaryOtpUid;
      _temporaryOtpUid = null;
      _temporaryOtpKind = null;
      await _scheduleSignOutForUid(priorTempUid);
    }

    final generation = ++_otpFlowGeneration;

    if (_pendingPhoneNumber != phoneNumber || _pendingOtpKind != kind) {
      _confirmationResult = null;
      _verificationId = null;
      _resendToken = null;
      _autoPhoneCredential = null;
    }
    _pendingOtpKind = kind;
    _verifiedSignUpPhoneNumber = null;
    _verifiedResetPhoneNumber = null;

    _otpLastRequestTime = now;
    _otpRequestCount++;

    if (_isWeb) {
      final result = await _auth.signInWithPhoneNumber(phoneNumber);
      if (generation != _otpFlowGeneration) {
        throw StateError('Verification was cancelled.');
      }
      _confirmationResult = result;
      _pendingPhoneNumber = phoneNumber;
      _pendingOtpKind = kind;
      return;
    }

    final completer = Completer<void>();
    _activeVerifyCompleter = completer;
    try {
      await _auth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        timeout: const Duration(seconds: 60),
        forceResendingToken:
            _pendingPhoneNumber == phoneNumber && _pendingOtpKind == kind
            ? _resendToken
            : null,
        verificationCompleted: (PhoneAuthCredential credential) {
          if (generation != _otpFlowGeneration) {
            if (!completer.isCompleted) {
              completer.completeError(
                StateError('Verification was cancelled.'),
              );
            }
            return;
          }
          _autoPhoneCredential = credential;
          _pendingPhoneNumber = phoneNumber;
          _pendingOtpKind = kind;
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        verificationFailed: (FirebaseAuthException error) {
          if (generation != _otpFlowGeneration) {
            if (!completer.isCompleted) {
              completer.completeError(
                StateError('Verification was cancelled.'),
              );
            }
            return;
          }
          if (!completer.isCompleted) {
            completer.completeError(error);
          }
        },
        codeSent: (String verificationId, int? resendToken) {
          if (generation != _otpFlowGeneration) {
            if (!completer.isCompleted) {
              completer.completeError(
                StateError('Verification was cancelled.'),
              );
            }
            return;
          }
          _verificationId = verificationId;
          _resendToken = resendToken;
          _pendingPhoneNumber = phoneNumber;
          _pendingOtpKind = kind;
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          if (generation != _otpFlowGeneration) return;
          _verificationId = verificationId;
        },
      );
      await completer.future;
    } finally {
      if (identical(_activeVerifyCompleter, completer)) {
        _activeVerifyCompleter = null;
      }
    }
  }

  Future<User> _confirmPendingPhoneOtp({
    required String phoneNumber,
    required String verificationCode,
    required String missingSessionMessage,
    required _OtpFlowKind kind,
    required int generation,
  }) async {
    if (phoneNumber != _pendingPhoneNumber || _pendingOtpKind != kind) {
      throw StateError(missingSessionMessage);
    }

    final trimmedCode = verificationCode.trim();
    final UserCredential credential;

    if (_isWeb) {
      final confirmation = _confirmationResult;
      if (confirmation == null) {
        throw StateError(missingSessionMessage);
      }
      if (!RegExp(r'^\d{6}$').hasMatch(trimmedCode)) {
        throw const FormatException('Enter the 6-digit verification code.');
      }
      credential = await confirmation.confirm(trimmedCode);
    } else {
      final autoCredential = _autoPhoneCredential;
      final verificationId = _verificationId;
      if (trimmedCode.isNotEmpty) {
        if (!RegExp(r'^\d{6}$').hasMatch(trimmedCode)) {
          throw const FormatException('Enter the 6-digit verification code.');
        }
        if (verificationId == null) {
          throw StateError(missingSessionMessage);
        }
        credential = await _auth.signInWithCredential(
          PhoneAuthProvider.credential(
            verificationId: verificationId,
            smsCode: trimmedCode,
          ),
        );
      } else if (autoCredential != null) {
        credential = await _auth.signInWithCredential(autoCredential);
      } else {
        throw const FormatException('Enter the 6-digit verification code.');
      }
    }

    final firebaseUser = credential.user ?? _auth.currentUser;
    if (generation != _otpFlowGeneration) {
      if (firebaseUser != null) {
        await _scheduleSignOutForUid(firebaseUser.uid);
      }
      throw StateError('Verification was cancelled.');
    }

    if (firebaseUser == null || firebaseUser.phoneNumber != phoneNumber) {
      if (firebaseUser != null) {
        await _scheduleSignOutForUid(firebaseUser.uid);
      }
      throw FirebaseAuthException(
        code: 'phone-verification-failed',
        message: 'Phone verification did not return a valid matching number.',
      );
    }
    return firebaseUser;
  }

  void _clearPendingOtpState() {
    _confirmationResult = null;
    _verificationId = null;
    _resendToken = null;
    _autoPhoneCredential = null;
    _pendingPhoneNumber = null;
    _pendingOtpKind = null;
    final completer = _activeVerifyCompleter;
    _activeVerifyCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(StateError('Verification was cancelled.'));
    }
  }

  Future<void> verifyPhoneForSignUp({
    required String rawPhoneNumber,
    required String verificationCode,
  }) async {
    final phoneNumber = PhoneNumberUtils.normalizePhMobile(rawPhoneNumber);
    if (phoneNumber == null) {
      throw StateError('Request a new verification code before signing up.');
    }

    if (_pendingSignOut != null) {
      await _awaitPendingSignOut();
    }
    try {
      _ensureNoPreExistingSession(kind: _OtpFlowKind.signUp);
    } catch (_) {
      if (_pendingOtpKind == _OtpFlowKind.signUp) {
        _clearPendingOtpState();
      }
      rethrow;
    }

    final generation = _otpFlowGeneration;
    final firebaseUser = await _confirmPendingPhoneOtp(
      phoneNumber: phoneNumber,
      verificationCode: verificationCode,
      missingSessionMessage:
          'Request a new verification code before signing up.',
      kind: _OtpFlowKind.signUp,
      generation: generation,
    );

    try {
      final tokenResult = await firebaseUser.getIdTokenResult(true);
      final tokenRole = tokenResult.claims?['role'];
      if (tokenRole != null && tokenRole != 'citizen') {
        throw FirebaseAuthException(
          code: 'account-already-exists',
          message: 'This phone number belongs to a staff account.',
        );
      }

      final userRef = _firestore.collection('users').doc(firebaseUser.uid);
      final existingProfile = await userRef.get();
      final hasPassword = firebaseUser.providerData.any(
        (provider) => provider.providerId == 'password',
      );
      if (existingProfile.exists) {
        final data = existingProfile.data();
        if (data?['role'] != 'citizen' || hasPassword) {
          throw FirebaseAuthException(
            code: 'account-already-exists',
            message:
                'This number is already registered. Please sign in instead.',
          );
        }
      }
    } catch (_) {
      await _scheduleSignOutForUid(firebaseUser.uid);
      rethrow;
    }

    if (generation != _otpFlowGeneration) {
      await _scheduleSignOutForUid(firebaseUser.uid);
      throw StateError('Verification was cancelled.');
    }

    _clearPendingOtpState();
    _verifiedResetPhoneNumber = null;
    _verifiedSignUpPhoneNumber = phoneNumber;
    _temporaryOtpUid = firebaseUser.uid;
    _temporaryOtpKind = _OtpFlowKind.signUp;
  }

  Future<void> completeCitizenSignUp({
    required String fullName,
    required String barangay,
    required String password,
  }) async {
    final firebaseUser = _auth.currentUser;
    final phoneNumber = _verifiedSignUpPhoneNumber;
    if (firebaseUser == null ||
        phoneNumber == null ||
        firebaseUser.phoneNumber != phoneNumber ||
        _temporaryOtpKind != _OtpFlowKind.signUp ||
        _temporaryOtpUid != firebaseUser.uid) {
      throw StateError('Verify your phone number before completing sign-up.');
    }

    final trimmedName = fullName.trim();
    final trimmedBarangay = barangay.trim();
    if (trimmedName.isEmpty || trimmedBarangay.isEmpty) {
      throw const FormatException('Enter your name and barangay.');
    }
    if (password.length < 8) {
      throw const FormatException('Use a password with at least 8 characters.');
    }

    final tokenResult = await firebaseUser.getIdTokenResult(true);
    final tokenRole = tokenResult.claims?['role'];
    if (tokenRole != null && tokenRole != 'citizen') {
      throw FirebaseAuthException(
        code: 'profile-role-mismatch',
        message: 'This phone number is not eligible for citizen registration.',
      );
    }

    final syntheticEmail = syntheticEmailForPhone(phoneNumber);
    final hasPasswordProvider = firebaseUser.providerData.any(
      (provider) => provider.providerId == 'password',
    );
    if (!hasPasswordProvider) {
      try {
        await firebaseUser.linkWithCredential(
          EmailAuthProvider.credential(
            email: syntheticEmail,
            password: password,
          ),
        );
      } on FirebaseAuthException catch (error) {
        if (error.code == 'provider-already-linked') {
          await firebaseUser.updatePassword(password);
        } else if (error.code == 'email-already-in-use' ||
            error.code == 'credential-already-in-use') {
          throw FirebaseAuthException(
            code: 'account-already-exists',
            message:
                'This phone number already has a linked login credential. Sign in or reset your password.',
          );
        } else {
          rethrow;
        }
      }
    } else {
      await firebaseUser.updatePassword(password);
    }

    await firebaseUser.updateDisplayName(trimmedName);
    await firebaseUser.getIdToken(true);

    final userRef = _firestore.collection('users').doc(firebaseUser.uid);
    final existingProfile = await userRef.get();
    if (existingProfile.exists) {
      if (existingProfile.data()?['role'] != 'citizen') {
        throw FirebaseAuthException(
          code: 'profile-role-mismatch',
          message: 'This phone number is not registered as a citizen account.',
        );
      }
      await userRef.update({
        'fullName': trimmedName,
        'barangay': trimmedBarangay,
      });
    } else {
      await userRef.set({
        'uid': firebaseUser.uid,
        'phoneNumber': phoneNumber,
        'fullName': trimmedName,
        'barangay': trimmedBarangay,
        'role': 'citizen',
        'isActive': true,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }

    final completedUid = firebaseUser.uid;
    _verifiedSignUpPhoneNumber = null;
    if (_temporaryOtpKind == _OtpFlowKind.signUp) {
      _temporaryOtpUid = null;
      _temporaryOtpKind = null;
    }
    _otpFlowGeneration++;
    await _scheduleSignOutForUid(completedUid);
  }

  Future<void> _cancelOtpFlow(_OtpFlowKind kind) {
    final hasPendingForKind = _pendingOtpKind == kind;
    final hasVerifiedForKind = kind == _OtpFlowKind.signUp
        ? _verifiedSignUpPhoneNumber != null
        : _verifiedResetPhoneNumber != null;
    final ownsTempForKind =
        _temporaryOtpUid != null && _temporaryOtpKind == kind;

    if (hasPendingForKind || hasVerifiedForKind || ownsTempForKind) {
      _otpFlowGeneration++;
    }
    if (hasPendingForKind) {
      _clearPendingOtpState();
    }
    if (kind == _OtpFlowKind.signUp) {
      _verifiedSignUpPhoneNumber = null;
    } else {
      _verifiedResetPhoneNumber = null;
    }

    if (!ownsTempForKind) {
      return Future<void>.value();
    }

    final tempUid = _temporaryOtpUid;
    _temporaryOtpUid = null;
    _temporaryOtpKind = null;
    return _scheduleSignOutForUid(tempUid);
  }

  Future<void> cancelCitizenSignUp() => _cancelOtpFlow(_OtpFlowKind.signUp);

  Future<UserModel> signInWithPhoneAndPassword({
    required String rawPhoneNumber,
    required String password,
  }) async {
    final phoneNumber = PhoneNumberUtils.normalizePhMobile(rawPhoneNumber);
    if (phoneNumber == null) {
      throw const FormatException(
        'Enter a valid Philippine mobile number, such as 0917 123 4567.',
      );
    }
    if (password.isEmpty) {
      throw const FormatException('Enter your password.');
    }

    if (_pendingSignOut != null) {
      await _awaitPendingSignOut();
    }
    _otpFlowGeneration++;
    _clearPendingOtpState();
    _verifiedSignUpPhoneNumber = null;
    _verifiedResetPhoneNumber = null;
    _temporaryOtpUid = null;
    _temporaryOtpKind = null;

    final primaryEmail = syntheticEmailForPhone(phoneNumber);
    UserCredential credential;
    try {
      credential = await _auth.signInWithEmailAndPassword(
        email: primaryEmail,
        password: password,
      );
    } on FirebaseAuthException catch (error) {
      final shouldTryLegacy =
          error.code == 'user-not-found' || error.code == 'invalid-credential';
      if (!shouldTryLegacy) {
        if (error.code == 'wrong-password') {
          throw FirebaseAuthException(
            code: 'invalid-credential',
            message: 'Incorrect mobile number or password.',
          );
        }
        rethrow;
      }

      final legacyEmail = legacySyntheticEmailForPhone(phoneNumber);
      try {
        credential = await _auth.signInWithEmailAndPassword(
          email: legacyEmail,
          password: password,
        );
      } on FirebaseAuthException catch (fallbackError) {
        if (fallbackError.code == 'user-not-found' ||
            fallbackError.code == 'wrong-password' ||
            fallbackError.code == 'invalid-credential') {
          throw FirebaseAuthException(
            code: 'invalid-credential',
            message: 'Incorrect mobile number or password.',
          );
        }
        rethrow;
      }
    }

    final user = credential.user ?? _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'invalid-credential',
        message: 'Incorrect mobile number or password.',
      );
    }

    try {
      final tokenResult = await user.getIdTokenResult(true);
      final tokenRole = tokenResult.claims?['role'];
      if (tokenRole != null && tokenRole != 'citizen') {
        throw FirebaseAuthException(
          code: 'citizen-role-not-authorized',
          message:
              'This account is not a citizen account. Use the staff portal to sign in.',
        );
      }

      final authPhone = user.phoneNumber;
      final normalizedAuthPhone = authPhone == null
          ? null
          : PhoneNumberUtils.normalizePhMobile(authPhone);
      if (normalizedAuthPhone == null || normalizedAuthPhone != phoneNumber) {
        throw FirebaseAuthException(
          code: 'phone-verification-required',
          message:
              'This account does not have a verified matching mobile number. Contact support or reset your password.',
        );
      }

      final profile = await _firestore.collection('users').doc(user.uid).get();
      final data = profile.data();
      if (!profile.exists ||
          data == null ||
          data['role'] != 'citizen' ||
          data['isActive'] != true) {
        throw FirebaseAuthException(
          code: 'citizen-profile-unavailable',
          message: 'Your citizen profile is unavailable. Contact support.',
        );
      }

      final profilePhoneRaw = data['phoneNumber'] as String?;
      final normalizedProfilePhone = profilePhoneRaw == null
          ? null
          : PhoneNumberUtils.normalizePhMobile(profilePhoneRaw);
      if (normalizedProfilePhone != phoneNumber) {
        throw FirebaseAuthException(
          code: 'phone-profile-mismatch',
          message: 'Your citizen profile is unavailable. Contact support.',
        );
      }

      _activeLoginUid = user.uid;
      return UserModel(
        uid: user.uid,
        email: _visibleCitizenEmail(data['email']),
        fullName:
            _optionalProfileString(data['fullName']) ??
            user.displayName ??
            'Citizen',
        phoneNumber: phoneNumber,
        role: 'citizen',
        barangay: _optionalProfileString(data['barangay']),
        emergencyContactName: _optionalProfileString(
          data['emergencyContactName'],
        ),
        emergencyContactPhone: _optionalProfileString(
          data['emergencyContactPhone'],
        ),
        isActive: true,
        createdAt:
            (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );
    } catch (_) {
      if (_activeLoginUid == user.uid) {
        _activeLoginUid = null;
      }
      final activeUid = _auth.currentUser?.uid;
      if (activeUid == null) {
        await _auth.signOut();
      } else if (activeUid == user.uid) {
        await _scheduleSignOutForUid(user.uid);
      }
      rethrow;
    }
  }

  Future<void> sendPasswordResetCode(String rawPhoneNumber) async {
    await _sendPhoneOtp(
      rawPhoneNumber: rawPhoneNumber,
      kind: _OtpFlowKind.passwordReset,
    );
  }

  Future<void> verifyPhoneForPasswordReset({
    required String rawPhoneNumber,
    required String verificationCode,
  }) async {
    final phoneNumber = PhoneNumberUtils.normalizePhMobile(rawPhoneNumber);
    if (phoneNumber == null) {
      throw StateError(
        'Request a new verification code before resetting your password.',
      );
    }

    if (_pendingSignOut != null) {
      await _awaitPendingSignOut();
    }
    try {
      _ensureNoPreExistingSession(kind: _OtpFlowKind.passwordReset);
    } catch (_) {
      if (_pendingOtpKind == _OtpFlowKind.passwordReset) {
        _clearPendingOtpState();
      }
      rethrow;
    }

    final generation = _otpFlowGeneration;
    final firebaseUser = await _confirmPendingPhoneOtp(
      phoneNumber: phoneNumber,
      verificationCode: verificationCode,
      missingSessionMessage:
          'Request a new verification code before resetting your password.',
      kind: _OtpFlowKind.passwordReset,
      generation: generation,
    );

    try {
      final tokenResult = await firebaseUser.getIdTokenResult(true);
      final tokenRole = tokenResult.claims?['role'];
      if (tokenRole != null && tokenRole != 'citizen') {
        throw FirebaseAuthException(
          code: 'citizen-role-not-authorized',
          message:
              'Staff accounts cannot reset passwords through citizen recovery.',
        );
      }

      final profile = await _firestore
          .collection('users')
          .doc(firebaseUser.uid)
          .get();
      final data = profile.data();
      final profilePhoneRaw = data?['phoneNumber'] as String?;
      final normalizedProfilePhone = profilePhoneRaw == null
          ? null
          : PhoneNumberUtils.normalizePhMobile(profilePhoneRaw);

      if (!profile.exists ||
          data == null ||
          data['role'] != 'citizen' ||
          data['isActive'] != true ||
          normalizedProfilePhone != phoneNumber) {
        throw FirebaseAuthException(
          code: 'citizen-profile-unavailable',
          message: 'No active citizen account was found for this mobile number.',
        );
      }
    } catch (_) {
      await _scheduleSignOutForUid(firebaseUser.uid);
      rethrow;
    }

    if (generation != _otpFlowGeneration) {
      await _scheduleSignOutForUid(firebaseUser.uid);
      throw StateError('Verification was cancelled.');
    }

    _clearPendingOtpState();
    _verifiedSignUpPhoneNumber = null;
    _verifiedResetPhoneNumber = phoneNumber;
    _temporaryOtpUid = firebaseUser.uid;
    _temporaryOtpKind = _OtpFlowKind.passwordReset;
  }

  Future<void> completeCitizenPasswordReset({
    required String newPassword,
  }) async {
    if (newPassword.length < 8) {
      throw const FormatException('Use a password with at least 8 characters.');
    }

    final firebaseUser = _auth.currentUser;
    final phoneNumber = _verifiedResetPhoneNumber;
    if (firebaseUser == null ||
        phoneNumber == null ||
        firebaseUser.phoneNumber != phoneNumber ||
        _temporaryOtpKind != _OtpFlowKind.passwordReset ||
        _temporaryOtpUid != firebaseUser.uid) {
      throw StateError(
        'Verify your phone number before setting a new password.',
      );
    }

    final resetUid = firebaseUser.uid;
    try {
      final tokenResult = await firebaseUser.getIdTokenResult(true);
      final tokenRole = tokenResult.claims?['role'];
      if (tokenRole != null && tokenRole != 'citizen') {
        throw FirebaseAuthException(
          code: 'citizen-role-not-authorized',
          message:
              'Staff accounts cannot reset passwords through citizen recovery.',
        );
      }

      final profile = await _firestore
          .collection('users')
          .doc(firebaseUser.uid)
          .get();
      final data = profile.data();
      final profilePhoneRaw = data?['phoneNumber'] as String?;
      final normalizedProfilePhone = profilePhoneRaw == null
          ? null
          : PhoneNumberUtils.normalizePhMobile(profilePhoneRaw);
      if (!profile.exists ||
          data == null ||
          data['role'] != 'citizen' ||
          data['isActive'] != true ||
          normalizedProfilePhone != phoneNumber) {
        throw FirebaseAuthException(
          code: 'citizen-profile-unavailable',
          message: 'No active citizen account was found for this mobile number.',
        );
      }

      final hasPasswordProvider = firebaseUser.providerData.any(
        (provider) => provider.providerId == 'password',
      );
      if (hasPasswordProvider) {
        await firebaseUser.updatePassword(newPassword);
      } else {
        try {
          await firebaseUser.linkWithCredential(
            EmailAuthProvider.credential(
              email: syntheticEmailForPhone(phoneNumber),
              password: newPassword,
            ),
          );
        } on FirebaseAuthException catch (error) {
          if (error.code == 'provider-already-linked') {
            await firebaseUser.updatePassword(newPassword);
          } else {
            rethrow;
          }
        }
      }
    } finally {
      _verifiedResetPhoneNumber = null;
      if (_temporaryOtpKind == _OtpFlowKind.passwordReset) {
        _temporaryOtpUid = null;
        _temporaryOtpKind = null;
      }
      _otpFlowGeneration++;
      await _scheduleSignOutForUid(resetUid);
    }
  }

  Future<void> cancelCitizenPasswordReset() =>
      _cancelOtpFlow(_OtpFlowKind.passwordReset);

  Future<UserModel?> restoreSession() async {
    if (_pendingSignOut != null) {
      await _awaitPendingSignOut();
    }
    final user = _auth.currentUser;
    if (user == null) return null;
    if (_temporaryOtpUid != null && user.uid == _temporaryOtpUid) {
      return null;
    }

    final tokenResult = await user.getIdTokenResult(true);
    final tokenRole = tokenResult.claims?['role'];
    if (tokenRole != null && tokenRole != 'citizen') {
      return null;
    }

    final profile = await _firestore.collection('users').doc(user.uid).get();
    final data = profile.data();
    if (!profile.exists ||
        data == null ||
        data['role'] != 'citizen' ||
        data['isActive'] != true) {
      await _scheduleSignOutForUid(user.uid);
      return null;
    }

    final authPhone = user.phoneNumber;
    final normalizedAuthPhone = authPhone == null
        ? null
        : PhoneNumberUtils.normalizePhMobile(authPhone);
    final profilePhoneRaw = data['phoneNumber'] as String?;
    final normalizedProfilePhone = profilePhoneRaw == null
        ? null
        : PhoneNumberUtils.normalizePhMobile(profilePhoneRaw);
    if (normalizedAuthPhone == null ||
        normalizedProfilePhone == null ||
        normalizedAuthPhone != normalizedProfilePhone) {
      await _scheduleSignOutForUid(user.uid);
      return null;
    }

    return UserModel(
      uid: user.uid,
      email: _visibleCitizenEmail(data['email']),
      fullName:
          _optionalProfileString(data['fullName']) ??
          user.displayName ??
          'Citizen',
      phoneNumber: normalizedProfilePhone,
      role: 'citizen',
      barangay: _optionalProfileString(data['barangay']),
      emergencyContactName: _optionalProfileString(
        data['emergencyContactName'],
      ),
      emergencyContactPhone: _optionalProfileString(
        data['emergencyContactPhone'],
      ),
      isActive: true,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Future<UserModel> updateCitizenProfile({
    required UserModel currentUser,
    required String fullName,
    required String barangay,
    String? emergencyContactName,
    String? emergencyContactPhone,
  }) async {
    final firebaseUser = _auth.currentUser;
    if (firebaseUser == null ||
        firebaseUser.uid != currentUser.uid ||
        (_temporaryOtpUid != null && firebaseUser.uid == _temporaryOtpUid)) {
      throw StateError('Sign in again before updating your profile.');
    }
    if (!currentUser.isCitizen || !currentUser.isActive) {
      throw FirebaseAuthException(
        code: 'citizen-role-not-authorized',
        message: 'Only active citizen accounts can update citizen profiles.',
      );
    }

    final validatedFullName = validateProfileFullName(fullName);
    final validatedBarangay = validateProfileBarangay(barangay);
    final validatedContactName = validateOptionalEmergencyContactName(
      emergencyContactName,
    );
    final validatedContactPhone = validateAndNormalizeEmergencyContactPhone(
      emergencyContactPhone,
    );

    await _firestore.collection('users').doc(firebaseUser.uid).update({
      'fullName': validatedFullName,
      'barangay': validatedBarangay,
      'emergencyContactName': validatedContactName,
      'emergencyContactPhone': validatedContactPhone,
    });

    if (firebaseUser.displayName != validatedFullName) {
      try {
        await firebaseUser.updateDisplayName(validatedFullName);
      } catch (_) {}
    }

    return currentUser.copyWith(
      fullName: validatedFullName,
      barangay: validatedBarangay,
      emergencyContactName: validatedContactName,
      emergencyContactPhone: validatedContactPhone,
    );
  }

  Future<void> signOut({String? expectedUid}) async {
    if (expectedUid != null) {
      if (_activeLoginUid == expectedUid) {
        _activeLoginUid = null;
      }
      await _scheduleSignOutForUid(expectedUid);
      return;
    }
    _otpFlowGeneration++;
    _clearPendingOtpState();
    _verifiedSignUpPhoneNumber = null;
    _verifiedResetPhoneNumber = null;
    _temporaryOtpUid = null;
    _temporaryOtpKind = null;
    _activeLoginUid = null;
    await _awaitPendingSignOut();
    await _auth.signOut();
  }
}
