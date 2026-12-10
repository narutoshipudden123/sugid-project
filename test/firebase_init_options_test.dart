import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/services/firebase_emulator_config.dart';
import 'package:sugid/services/firebase_options.dart';

void main() {
  group('FirebaseEmulatorConfig.resolveInitOptions', () {
    test('returns null on Android production so native google-services.json is used', () {
      final options = FirebaseEmulatorConfig.resolveInitOptions(
        isWeb: false,
        targetPlatform: TargetPlatform.android,
        useEmulators: false,
      );

      expect(options, isNull);
    });

    test('returns explicit Web options on Web desktop production', () {
      final options = FirebaseEmulatorConfig.resolveInitOptions(
        isWeb: true,
        targetPlatform: TargetPlatform.windows,
        useEmulators: false,
      );

      expect(options, isNotNull);
      expect(options!.projectId, AppConstants.firebaseProjectId);
      expect(options.appId, AppConstants.firebaseAppId);
    });

    test('returns explicit Web options on Android mobile browser (kIsWeb = true)', () {
      final options = FirebaseEmulatorConfig.resolveInitOptions(
        isWeb: true,
        targetPlatform: TargetPlatform.android,
        useEmulators: false,
      );

      expect(options, isNotNull);
      expect(options!.projectId, AppConstants.firebaseProjectId);
      expect(options.appId, AppConstants.firebaseAppId);
    });

    test('returns explicit emulator options on Android when emulators are enabled', () {
      final options = FirebaseEmulatorConfig.resolveInitOptions(
        isWeb: false,
        targetPlatform: TargetPlatform.android,
        useEmulators: true,
      );

      expect(options, same(emulatorFirebaseOptions));
      expect(options!.projectId, 'demo-sugid');
      expect(options.projectId, isNot(AppConstants.firebaseProjectId));
    });

    test('returns explicit emulator options on Web when emulators are enabled', () {
      final options = FirebaseEmulatorConfig.resolveInitOptions(
        isWeb: true,
        targetPlatform: TargetPlatform.windows,
        useEmulators: true,
      );

      expect(options, same(emulatorFirebaseOptions));
      expect(options!.projectId, 'demo-sugid');
    });

    test('preserves explicit non-Android platform options when emulators are disabled', () {
      final iosOptions = FirebaseEmulatorConfig.resolveInitOptions(
        isWeb: false,
        targetPlatform: TargetPlatform.iOS,
        useEmulators: false,
      );

      expect(iosOptions, isNotNull);
      expect(iosOptions!.projectId, AppConstants.firebaseProjectId);
      expect(iosOptions.appId, contains(':ios:'));
    });
  });
}
