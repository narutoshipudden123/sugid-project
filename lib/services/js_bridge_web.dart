import 'dart:convert';
import 'dart:js_interop' as js;
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';

class JsBridgeService {
  static Future<Map<String, dynamic>?> pickPhotoEvidence({
    int maxSizeBytes = 5242880,
  }) async {
    try {
      final bridge = js.globalContext['sugidBridge'] as js.JSObject?;
      if (bridge != null) {
        final promise = bridge.callMethod(
          'pickPhotoEvidence'.toJS,
          maxSizeBytes.toJS,
        ) as js.JSPromise;
        final jsResult = await promise.toDart;
        if (jsResult != null) {
          final jsonStr = (jsResult as js.JSString).toDart;
          return json.decode(jsonStr) as Map<String, dynamic>;
        }
      }
    } catch (e) {
      debugPrint('[JsBridgeService] Photo evidence pick error: $e');
    }
    return null;
  }

  static void playEmergencyTone(String type) {
    try {
      final bridge = js.globalContext['sugidBridge'] as js.JSObject?;
      bridge?.callMethod('playEmergencyTone'.toJS, type.toJS);
    } catch (e) {
      debugPrint('[JsBridgeService] Audio play error: $e');
    }
  }

  static void callEmergencyNumber(String phoneNumber) {
    try {
      final bridge = js.globalContext['sugidBridge'] as js.JSObject?;
      bridge?.callMethod('callEmergencyNumber'.toJS, phoneNumber.toJS);
    } catch (e) {
      debugPrint('[JsBridgeService] Emergency call error: $e');
    }
  }

  static void openGoogleMaps(double lat, double lng) {
    try {
      final bridge = js.globalContext['sugidBridge'] as js.JSObject?;
      bridge?.callMethod('openGoogleMaps'.toJS, lat.toJS, lng.toJS);
    } catch (e) {
      debugPrint('[JsBridgeService] Google Maps launch error: $e');
    }
  }

  static void requestNotificationPermission() {
    try {
      final bridge = js.globalContext['sugidBridge'] as js.JSObject?;
      bridge?.callMethod('requestNotificationPermission'.toJS);
    } catch (e) {
      debugPrint('[JsBridgeService] Notification permission error: $e');
    }
  }

  static void showEmergencyNotification(String title, String body) {
    try {
      final bridge = js.globalContext['sugidBridge'] as js.JSObject?;
      bridge?.callMethod(
        'showEmergencyNotification'.toJS,
        title.toJS,
        body.toJS,
      );
    } catch (e) {
      debugPrint('[JsBridgeService] Notification dispatch error: $e');
    }
  }

  static void broadcastIncidentEvent(String type, String incidentId) {
    try {
      final bridge = js.globalContext['sugidBridge'] as js.JSObject?;
      bridge?.callMethod(
        'broadcastIncidentEvent'.toJS,
        type.toJS,
        incidentId.toJS,
      );
    } catch (e) {
      debugPrint('[JsBridgeService] Broadcast error: $e');
    }
  }
}
