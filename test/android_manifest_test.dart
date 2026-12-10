import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AndroidManifest.xml configuration', () {
    late String manifest;
    late String queriesBlock;

    setUpAll(() {
      final file = File('android/app/src/main/AndroidManifest.xml');
      expect(file.existsSync(), isTrue);
      manifest = file.readAsStringSync();

      final queriesMatch = RegExp(
        r'<queries>([\s\S]*?)</queries>',
      ).firstMatch(manifest);
      expect(
        queriesMatch,
        isNotNull,
        reason: 'AndroidManifest.xml must declare a <queries> block',
      );
      queriesBlock = queriesMatch!.group(1)!;
    });

    test('sets application label to exact SUGID branding', () {
      expect(
        RegExp(r'android:label="SUGID"').hasMatch(manifest),
        isTrue,
      );
      expect(
        RegExp(r'android:label="sugid"').hasMatch(manifest),
        isFalse,
      );
    });

    test('declares ACTION_VIEW for tel scheme inside <queries>', () {
      final telIntentPattern = RegExp(
        r'<intent>\s*'
        r'<action\s+android:name="android\.intent\.action\.VIEW"\s*/>\s*'
        r'<data\s+android:scheme="tel"\s*/>\s*'
        r'</intent>',
      );
      expect(telIntentPattern.hasMatch(queriesBlock), isTrue);
    });

    test('preserves existing ACTION_PROCESS_TEXT declaration inside <queries>', () {
      final processTextPattern = RegExp(
        r'<intent>\s*'
        r'<action\s+android:name="android\.intent\.action\.PROCESS_TEXT"\s*/>\s*'
        r'<data\s+android:mimeType="text/plain"\s*/>\s*'
        r'</intent>',
      );
      expect(processTextPattern.hasMatch(queriesBlock), isTrue);
    });

    test('does not include unnecessary schemes or ACTION_DIAL in <queries>', () {
      expect(
        RegExp(r'android:scheme="(?:https?|sms|mailto)"').hasMatch(queriesBlock),
        isFalse,
      );
      expect(
        queriesBlock.contains('android.intent.action.DIAL'),
        isFalse,
      );
    });

    test('preserves existing launcher intent filter and required permissions', () {
      expect(manifest.contains('android.intent.action.MAIN'), isTrue);
      expect(manifest.contains('android.intent.category.LAUNCHER'), isTrue);
      expect(manifest.contains('android.permission.ACCESS_FINE_LOCATION'), isTrue);
      expect(manifest.contains('android.permission.ACCESS_COARSE_LOCATION'), isTrue);
      expect(manifest.contains('android.permission.INTERNET'), isTrue);
      expect(manifest.contains('android.permission.CAMERA'), isTrue);
    });
  });
}
