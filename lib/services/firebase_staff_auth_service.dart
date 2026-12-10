import 'package:firebase_auth/firebase_auth.dart';

import '../models/user_model.dart';

class FirebaseStaffAuthService {
  FirebaseStaffAuthService(this._auth);

  final FirebaseAuth _auth;

  String? get currentUid => _auth.currentUser?.uid;

  Future<UserModel> signIn({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'staff-user-unavailable',
        message: 'The staff account could not be loaded.',
      );
    }

    try {
      return await _staffProfile(user, forceRefresh: true);
    } catch (_) {
      final activeUid = _auth.currentUser?.uid;
      if (activeUid == null || activeUid == user.uid) {
        await _auth.signOut();
      }
      rethrow;
    }
  }

  Future<UserModel?> restoreSession({bool forceRefresh = false}) async {
    final user = _auth.currentUser;
    if (user == null) return null;

    final token = await user.getIdTokenResult(forceRefresh);
    final role = token.claims?['role'];
    if (!const {'dispatcher', 'admin', 'agency'}.contains(role)) return null;
    return _staffProfile(user);
  }

  Future<UserModel> _staffProfile(
    User user, {
    bool forceRefresh = false,
  }) async {
    final token = await user.getIdTokenResult(forceRefresh);
    final claims = token.claims ?? const <String, dynamic>{};
    final role = claims['role'];
    if (!const {'dispatcher', 'admin', 'agency'}.contains(role)) {
      throw FirebaseAuthException(
        code: 'staff-role-not-authorized',
        message:
            'This account is not provisioned for staff access. Contact the SUGID administrator.',
      );
    }

    final agency = claims['agency'];
    if (role == 'agency' && (agency is! String || agency.trim().isEmpty)) {
      throw FirebaseAuthException(
        code: 'agency-claim-required',
        message:
            'The agency account is missing its assigned-agency authorization.',
      );
    }

    final isActiveFromClaim = claims['isActive'];
    final isActive = isActiveFromClaim == true;

    final fullName = claims['name'] as String? ?? user.displayName;
    return UserModel(
      uid: user.uid,
      email: user.email ?? '',
      fullName: fullName?.trim().isNotEmpty == true
          ? fullName!.trim()
          : (role == 'agency' ? agency as String : user.email ?? 'Staff'),
      role: role as String,
      department: role == 'agency'
          ? agency as String
          : claims['department'] as String?,
      isActive: isActive,
      createdAt: DateTime.now(),
    );
  }

  Future<void> signOut({String? expectedUid}) async {
    if (expectedUid != null && _auth.currentUser?.uid != expectedUid) {
      return;
    }
    await _auth.signOut();
  }
}
