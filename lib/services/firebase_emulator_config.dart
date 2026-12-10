import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import 'firebase_options.dart';

class FirebaseEmulatorConfig {
  static const bool enabled = bool.fromEnvironment(
    'SUGID_USE_FIREBASE_EMULATORS',
    defaultValue: false,
  );

  static const String host = String.fromEnvironment(
    'SUGID_FIREBASE_EMULATOR_HOST',
    defaultValue: '127.0.0.1',
  );

  static const int authPort = int.fromEnvironment(
    'SUGID_FIREBASE_AUTH_PORT',
    defaultValue: 9099,
  );

  static const int firestorePort = int.fromEnvironment(
    'SUGID_FIREBASE_FIRESTORE_PORT',
    defaultValue: 8080,
  );

  static const int storagePort = int.fromEnvironment(
    'SUGID_FIREBASE_STORAGE_PORT',
    defaultValue: 9199,
  );

  static FirebaseOptions get options =>
      enabled ? emulatorFirebaseOptions : firebaseOptions;

  static FirebaseOptions? resolveInitOptions({
    bool isWeb = kIsWeb,
    TargetPlatform? targetPlatform,
    bool useEmulators = enabled,
  }) {
    if (useEmulators) {
      return emulatorFirebaseOptions;
    }

    final platform = targetPlatform ?? defaultTargetPlatform;
    if (!isWeb && platform == TargetPlatform.android) {
      return null;
    }

    return resolveFirebaseOptions(
      isWeb: isWeb,
      targetPlatform: platform,
    );
  }

  static Future<void> connect() async {
    if (!enabled) return;

    await FirebaseAuth.instance.useAuthEmulator(host, authPort);
    FirebaseFirestore.instance.useFirestoreEmulator(host, firestorePort);
    await FirebaseStorage.instance.useStorageEmulator(host, storagePort);
  }
}
