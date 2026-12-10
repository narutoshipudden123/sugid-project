class AppConstants {
  static const String appName = 'SUGID';
  static const String appTagline = 'Disaster & Public Safety Incident Dispatch';
  static const String targetCity = 'Iloilo City';

  static const double defaultLat = 10.7202;
  static const double defaultLng = 122.5621;

  static const String mapboxAccessToken = String.fromEnvironment(
    'MAPBOX_ACCESS_TOKEN',
    defaultValue: '',
  );
  static const String mapboxStyleDark = 'mapbox/dark-v11';
  static const String mapboxStyleStreets = 'mapbox/streets-v12';

  static const String firebaseApiKey = 'AIzaSyBOxkPrf5DWx5An6J4nfBUODXiSrNW6sY0';
  static const String firebaseAuthDomain = 'sugid-5f349.firebaseapp.com';
  static const String firebaseProjectId = 'sugid-5f349';
  static const String firebaseStorageBucket = 'sugid-5f349.firebasestorage.app';
  static const String firebaseMessagingSenderId = '996718702484';
  static const String firebaseAppId = '1:996718702484:web:d5da80a8eb2cb2c458a981';
  static const String firebaseMeasurementId = 'G-BQ87R9N3YE';
  static const String firestoreBaseUrl =
      'https://firestore.googleapis.com/v1/projects/$firebaseProjectId/databases/(default)/documents';

  static const int maxPhotoEvidenceSizeBytes = 5 * 1024 * 1024;
  static const double maxPhotoEvidenceSizeMB = 5.0;
  static const String maxPhotoEvidenceErrorMsg =
      'Security Policy: Photo evidence exceeds the 5MB maximum file size limit. Please choose an image smaller than 5MB.';

  static String getMapboxStaticUrl({
    required double lat,
    required double lng,
    int zoom = 14,
    int width = 600,
    int height = 350,
    String pinColor = 'ef4444',
  }) {
    return 'https://api.mapbox.com/styles/v1/$mapboxStyleDark/static/pin-s+$pinColor($lng,$lat)/$lng,$lat,$zoom,0/${width}x$height?access_token=$mapboxAccessToken';
  }

  static const List<String> categories = ['Fire', 'Flood', 'Accident', 'Hazard'];

  static const String statusPending = 'Pending';
  static const String statusVerified = 'Verified';
  static const String statusDispatched = 'Dispatched';
  static const String statusAcknowledged = 'Acknowledged';
  static const String statusInProgress = 'InProgress';
  static const String statusResolved = 'Resolved';
  static const String statusRejected = 'Rejected';

  static const List<String> statuses = [
    statusPending,
    statusVerified,
    statusDispatched,
    statusAcknowledged,
    statusInProgress,
    statusResolved,
    statusRejected,
  ];

  static const String priorityStandard = 'Standard';
  static const String priorityHigh = 'High';
  static const String priorityUrgent = 'Urgent';

  static const List<String> canonicalAgencies = [
    'Bureau of Fire Protection (BFP Iloilo)',
    'Iloilo City Emergency Response (ICER)',
    'Philippine National Police (ICPO)',
    'CDRRMO Iloilo Operations Center',
    'MORE Electric Power Corp (Technical)',
    'Philippine Red Cross - Iloilo Chapter',
  ];

  static bool isCanonicalAgency(String? agency) =>
      agency != null && canonicalAgencies.contains(agency);

  static const List<String> barangays = [
    'City Proper - Calle Real',
    'City Proper - Ortiz',
    'City Proper - General Hughes',
    'Jaro - Plaza Rizal',
    'Jaro - Quintin Salas',
    'Jaro - Sambag',
    'Jaro - Dungon B',
    'Mandurriao - Diversion Road',
    'Mandurriao - Tabuc Suba',
    'Mandurriao - San Rafael',
    'Mandurriao - Megaworld',
    'Molo - San Pedro',
    'Molo - Boulevard',
    'Molo - Calumpang',
    'La Paz - Baldoza',
    'La Paz - Nabitasan',
    'La Paz - Magdalo',
    'Arevalo - Sto. Niño Sur',
    'Arevalo - Villa Beach',
    'Lapuz - Bo. Obrero',
    'Lapuz - Loboc',
  ];

  static const List<Map<String, String>> hotlines = [
    {
      'agency': 'CDRRMO Iloilo Operations Center',
      'number': '(033) 333-2333 / 0917-814-1111',
      'category': 'Disaster & Rescue',
      'icon': 'shield_outlined',
    },
    {
      'agency': 'Bureau of Fire Protection (BFP Iloilo)',
      'number': '(033) 337-3011 / 160',
      'category': 'Fire Emergency',
      'icon': 'local_fire_department',
    },
    {
      'agency': 'Iloilo City Emergency Response (ICER)',
      'number': '(033) 333-1111',
      'category': 'Medical & Ambulance',
      'icon': 'medical_services',
    },
    {
      'agency': 'Philippine National Police (ICPO)',
      'number': '(033) 337-0400 / 911',
      'category': 'Police Assistance',
      'icon': 'local_police',
    },
    {
      'agency': 'Philippine Red Cross - Iloilo Chapter',
      'number': '(033) 337-5950',
      'category': 'Blood & Disaster Relief',
      'icon': 'favorite',
    },
  ];
}
