import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import '../config/constants.dart';

const String _webAppId = '1:996718702484:web:d5da80a8eb2cb2c458a981';
const String _androidAppId = '1:996718702484:android:b1e41e0ca32a4bdd58a981';
const String _iosAppId = '1:996718702484:ios:your-ios-app-id-here';

final FirebaseOptions _defaultOptions = FirebaseOptions(
  apiKey: AppConstants.firebaseApiKey,
  authDomain: AppConstants.firebaseAuthDomain,
  projectId: AppConstants.firebaseProjectId,
  storageBucket: AppConstants.firebaseStorageBucket,
  messagingSenderId: AppConstants.firebaseMessagingSenderId,
  appId: _webAppId,
  measurementId: AppConstants.firebaseMeasurementId,
);

final FirebaseOptions _androidOptions = FirebaseOptions(
  apiKey: AppConstants.firebaseApiKey,
  authDomain: AppConstants.firebaseAuthDomain,
  projectId: AppConstants.firebaseProjectId,
  storageBucket: AppConstants.firebaseStorageBucket,
  messagingSenderId: AppConstants.firebaseMessagingSenderId,
  appId: _androidAppId,
);

final FirebaseOptions _iosOptions = FirebaseOptions(
  apiKey: AppConstants.firebaseApiKey,
  authDomain: AppConstants.firebaseAuthDomain,
  projectId: AppConstants.firebaseProjectId,
  storageBucket: AppConstants.firebaseStorageBucket,
  messagingSenderId: AppConstants.firebaseMessagingSenderId,
  appId: _iosAppId,
);

final FirebaseOptions emulatorFirebaseOptions = FirebaseOptions(
  apiKey: 'demo-api-key',
  authDomain: 'demo-sugid.firebaseapp.com',
  projectId: 'demo-sugid',
  storageBucket: 'demo-sugid.appspot.com',
  messagingSenderId: 'demo-sugid',
  appId: 'demo-sugid',
);

FirebaseOptions resolveFirebaseOptions({
  bool isWeb = kIsWeb,
  TargetPlatform? targetPlatform,
}) {
  if (isWeb) {
    return _defaultOptions;
  }

  final platform = targetPlatform ?? defaultTargetPlatform;
  return switch (platform) {
    TargetPlatform.android => _androidOptions,
    TargetPlatform.iOS => _iosOptions,
    TargetPlatform.macOS => _iosOptions,
    _ => _defaultOptions,
  };
}

FirebaseOptions get firebaseOptions => resolveFirebaseOptions();

FirebaseOptions getFirebaseOptionsForPlatform() {
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      return _androidOptions;
    case TargetPlatform.iOS:
      return _iosOptions;
    case TargetPlatform.macOS:
      return _iosOptions;
    default:
      return _defaultOptions;
  }
}
