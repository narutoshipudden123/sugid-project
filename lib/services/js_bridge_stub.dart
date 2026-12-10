class JsBridgeService {
  static Future<Map<String, dynamic>?> pickPhotoEvidence({
    int maxSizeBytes = 5242880,
  }) async => null;

  static void playEmergencyTone(String type) {}

  static void callEmergencyNumber(String phoneNumber) {}

  static void openGoogleMaps(double lat, double lng) {}

  static void requestNotificationPermission() {}

  static void showEmergencyNotification(String title, String body) {}

  static void broadcastIncidentEvent(String type, String incidentId) {}
}
