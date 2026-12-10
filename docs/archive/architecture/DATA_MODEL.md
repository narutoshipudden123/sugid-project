# SUGID — Database & Storage Data Model Specification

> **Document Version:** 1.0.0  
> **Status:** Firestore Schema & Cloud Storage Specification  
> **Backend Engine:** Google Cloud Firestore (NoSQL Document Store) & Cloud Storage  

---

## 1. Firestore Schema Architecture

The database architecture is structured around four primary root collections:
1. `/users/{uid}` — User profiles, roles, and emergency contact details.
2. `/incidents/{incidentId}` — Core incident reports, spatial coordinates, priority, and triage status.
3. `/advisories/{advisoryId}` — Official public safety broadcasts and disaster alerts.
4. `/agencies/{agencyId}` — Authorized first responder departments and dispatch stations.

---

## 2. Collection Schemas & Field Definitions

### 2.1 Collection: `/users/{uid}`
Represents all system users (Citizens, Dispatchers, and Administrators). The document ID matches the Firebase Authentication `user.uid`.

| Field Name | Dart Type | Firestore Type | Nullable | Default / Constraints | Description |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `uid` | `String` | `string` | No | Required; matches Auth UID | Unique user identifier. |
| `email` | `String` | `string` | No | Valid email format | Primary contact/login email. |
| `fullName` | `String` | `string` | No | Min 2 chars | Full legal or registered name. |
| `phoneNumber` | `String?` | `string` | Yes | E.164 format (e.g. `+639...`) | Verified mobile number for SMS/OTP. |
| `role` | `String` | `string` | No | `'citizen'`, `'dispatcher'`, `'admin'` | System authorization role. |
| `department` | `String?` | `string` | Yes | Required for staff | Assigned department (e.g. `CDRRMO`, `BFP`, `PNP`). |
| `barangay` | `String?` | `string` | Yes | Must be in Iloilo City barangay list | Residential barangay of citizen. |
| `emergencyContactName` | `String?` | `string` | Yes | Optional | Contact person for citizen in crisis. |
| `emergencyContactPhone` | `String?` | `string` | Yes | E.164 format | Phone number of emergency contact. |
| `isActive` | `bool` | `boolean` | No | Default: `true` | Account status flag. |
| `createdAt` | `DateTime` | `timestamp` | No | Server timestamp | Account creation time. |
| `updatedAt` | `DateTime` | `timestamp` | No | Server timestamp | Profile last update time. |

---

### 2.2 Collection: `/incidents/{incidentId}`
Stores all incoming emergency reports, spatial metadata, triage records, and response lifecycle updates.

| Field Name | Dart Type | Firestore Type | Nullable | Default / Constraints | Description |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `id` | `String` | `string` | No | Auto-generated UID | Unique incident document ID. |
| `reporterId` | `String` | `string` | No | User UID | UID of citizen who submitted report. |
| `reporterName` | `String` | `string` | No | String | Cached reporter name for quick dispatch view. |
| `reporterPhone` | `String` | `string` | No | E.164 string | Contact phone for dispatcher callback. |
| `category` | `String` | `string` | No | `'Fire'`, `'Flood'`, `'Accident'`, `'Hazard'` | Incident classification. |
| `description` | `String` | `string` | No | Min 10, Max 1000 chars | Citizen's narrative of the emergency. |
| `photoUrl` | `String?` | `string` | Yes | Valid HTTPS URL | Cloud Storage download URL of photo. |
| `storagePath` | `String?` | `string` | Yes | Cloud Storage path | Internal path (e.g., `incidents/{id}/evidence.jpg`). |
| `latitude` | `double` | `number` | No | Double (-90 to 90) | Latitude coordinate for web map rendering. |
| `longitude` | `double` | `number` | No | Double (-180 to 180) | Longitude coordinate for web map rendering. |
| `geoPoint` | `GeoPoint` | `geopoint` | No | Firestore GeoPoint | Native spatial point for geo-queries. |
| `address` | `String?` | `string` | Yes | Reverse-geocoded address | Human-readable street / landmark. |
| `barangay` | `String` | `string` | No | Valid Iloilo barangay | Barangay jurisdiction of incident. |
| `city` | `String` | `string` | No | Default: `'Iloilo City'` | City jurisdiction. |
| `status` | `String` | `string` | No | `'Pending'`, `'Verified'`, `'Dispatched'`, `'InProgress'`, `'Resolved'`, `'Rejected'` | Operational lifecycle status. |
| `priority` | `String` | `string` | No | `'Standard'`, `'High'`, `'Urgent'` | Calculated or dispatcher-assigned urgency. |
| `assignedAgency` | `String?` | `string` | Yes | Agency ID or Name | Primary responding agency (e.g. `'BFP Iloilo'`). |
| `assignedResponderId` | `String?` | `string` | Yes | Staff UID | Specific responder or vehicle unit code. |
| `resolutionNotes`| `String?` | `string` | Yes | Max 2000 chars | Dispatcher final log on resolution or rejection. |
| `statusHistory` | `List<Map>`| `array<map>` | No | Default: `[]` | Audit trail of status transitions with timestamp & user UID. |
| `createdAt` | `DateTime` | `timestamp` | No | Server timestamp | Submission timestamp. |
| `updatedAt` | `DateTime` | `timestamp` | No | Server timestamp | Last triage or update timestamp. |

#### Structure of `statusHistory` Array Item
```json
{
  "status": "Verified",
  "changedByUid": "user_abc123",
  "changedByName": "Dispatcher Juan Dela Cruz",
  "timestamp": "2026-10-19T14:30:00Z",
  "note": "Confirmed structural fire via attached photo and BFP hotline check."
}
```

---

### 2.3 Collection: `/advisories/{advisoryId}`
Stores official public safety broadcasts, typhoon warnings, flood advisories, and disaster notices.

| Field Name | Dart Type | Firestore Type | Nullable | Constraints | Description |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `id` | `String` | `string` | No | Auto UID | Unique advisory ID. |
| `title` | `String` | `string` | No | Min 5 chars | Headline of the advisory. |
| `content` | `String` | `string` | No | Markdown / Plaintext | Detailed instructions or advisory body. |
| `severity` | `String` | `string` | No | `'Advisory'`, `'Watch'`, `'Warning'` | Urgency level of advisory. |
| `targetBarangays`| `List<String>`| `array<string>`| No | Default `['ALL']` | Targeted barangays or city-wide. |
| `authorUid` | `String` | `string` | No | Admin UID | Administrator who issued the broadcast. |
| `publishedAt` | `DateTime` | `timestamp` | No | Timestamp | Publication timestamp. |
| `expiresAt` | `DateTime?`| `timestamp` | Yes | Optional expiry | Date/time after which alert auto-archives. |
| `isActive` | `bool` | `boolean` | No | Default `true` | Visibility flag for public feed. |

---

### 2.4 Collection: `/agencies/{agencyId}`
Stores the directory and operational status of recognized emergency response units in Iloilo City.

| Field Name | Dart Type | Firestore Type | Description |
| :--- | :--- | :--- | :--- |
| `id` | `String` | `string` | Agency identifier (e.g. `'bfp_iloilo'`). |
| `name` | `String` | `string` | Agency display name (e.g. `'Bureau of Fire Protection - Iloilo'`). |
| `shortName` | `String` | `string` | Acronym (e.g. `'BFP'`). |
| `primaryCategory`| `String` | `string` | Primary incident category handled (e.g. `'Fire'`). |
| `contactHotline` | `String` | `string` | Primary 24/7 emergency telephone number. |
| `stationAddress` | `String` | `string` | Physical station headquarters in Iloilo City. |
| `isActive` | `bool` | `boolean` | Operational availability flag. |

---

## 3. Incident Priority & Lifecycle State Machine

### 3.1 Initial Priority Assignment Rules
When an incident is submitted by a citizen, the initial priority is calculated programmatically before saving:

```dart
String calculateInitialPriority(String category, {bool isSevere = false}) {
  switch (category) {
    case 'Fire':
      return 'High'; // Structural fires immediately threaten life and property
    case 'Flood':
      return isSevere ? 'High' : 'Standard';
    case 'Accident':
      return 'Standard'; // May be escalated to High/Urgent upon injury report
    case 'Hazard':
    default:
      return 'Standard';
  }
}
```

### 3.2 State Machine Transitions & Authorization Matrix

| Transition | From State | To State | Permitted Roles | Required Conditions |
| :--- | :--- | :--- | :--- | :--- |
| **Submit** | `[None]` | `Pending` | `citizen`, `dispatcher`, `admin` | Required category, description, and GPS coordinates. |
| **Verify** | `Pending` | `Verified` | `dispatcher`, `admin` | Evidence reviewed; coordinates confirmed. |
| **Reject** | `Pending` | `Rejected` | `dispatcher`, `admin` | Duplicate, test, spam, or false alarm. Requires rejection note. |
| **Dispatch** | `Verified` | `Dispatched` | `dispatcher`, `admin` | `assignedAgency` must be specified. |
| **Deploy** | `Dispatched` | `InProgress` | `dispatcher`, `admin` | First responders acknowledged or on scene. |
| **Resolve** | `InProgress` | `Resolved` | `dispatcher`, `admin` | Emergency cleared. `resolutionNotes` required. |
| **Reopen** | `Resolved` | `InProgress` | `admin` | Rare edge case where hazard reignites. |

---

## 4. Cloud Storage Architecture

### 4.1 Storage Directory Layout
```
gs://<firebase-project>.appspot.com/
└── incidents/
    └── {incidentId}/
        └── evidence_{timestamp}.jpg
```

### 4.2 File Upload Constraints & Validation Invariants
1. **Allowed MIME Types:** `image/jpeg`, `image/png`, `image/webp`. Executable files, PDFs, or arbitrary binaries are strictly rejected.
2. **Maximum File Size:** $5.0 \text{ MB}$ ($5,242,880 \text{ bytes}$). Client compresses images before transmission to minimize bandwidth consumption on mobile networks.
3. **Immutability:** Once uploaded, incident evidence files cannot be replaced or overwritten by citizens, preserving the forensic chain of custody for emergency investigation.

---

## 5. Required Firestore Composite Indexes

To support compound queries without client-side sorting bottlenecks, the following composite indexes are required in `firestore.indexes.json`:

```json
{
  "indexes": [
    {
      "collectionGroup": "incidents",
      "queryScope": "COLLECTION",
      "fields": [
        { "fieldPath": "status", "order": "ASCENDING" },
        { "fieldPath": "priority", "order": "DESCENDING" },
        { "fieldPath": "createdAt", "order": "DESCENDING" }
      ]
    },
    {
      "collectionGroup": "incidents",
      "queryScope": "COLLECTION",
      "fields": [
        { "fieldPath": "reporterId", "order": "ASCENDING" },
        { "fieldPath": "createdAt", "order": "DESCENDING" }
      ]
    },
    {
      "collectionGroup": "advisories",
      "queryScope": "COLLECTION",
      "fields": [
        { "fieldPath": "isActive", "order": "ASCENDING" },
        { "fieldPath": "publishedAt", "order": "DESCENDING" }
      ]
    }
  ]
}
```
