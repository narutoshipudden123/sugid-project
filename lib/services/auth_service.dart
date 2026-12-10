import 'dart:async';

import '../models/user_model.dart';

class AuthService {
  UserModel? _currentUser;
  final _userController = StreamController<UserModel?>.broadcast();

  AuthService({bool useDemoSession = false}) {
    _currentUser = null;
    _userController.add(_currentUser);
  }

  UserModel? get currentUser => _currentUser;
  Stream<UserModel?> get authStateChanges => _userController.stream;

  void setCurrentUser(UserModel? user) {
    _currentUser = user;
    _userController.add(user);
  }

  Future<void> signOut() async {
    _currentUser = null;
    _userController.add(null);
  }
}
