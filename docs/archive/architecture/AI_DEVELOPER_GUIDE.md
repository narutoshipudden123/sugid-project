# SUGID — AI Developer Onboarding & Architectural Guide

> **Audience:** AI Coding Assistants & New Engineers  
> **Mandatory Rule:** Read this document BEFORE proposing or executing modifications to the SUGID codebase.  
> **Repository Root:** `c:\Users\TO GOD BE THE GLORY\Desktop\adiance web`  

---

## 1. Project In Three Sentences

1. **SUGID** is an emergency incident reporting, spatial monitoring, prioritization, and dispatch coordination system specifically engineered for **Iloilo City, Philippines**.
2. It bridges citizens in distress directly with the Iloilo City Disaster Risk Reduction and Management Office (CDRRMO), Bureau of Fire Protection (BFP), PNP, and ICER first responders.
3. The platform is architected as a **Flutter Web** single-page application powered by **Google Firebase** (Authentication, Cloud Firestore, Cloud Storage, and Firebase Cloud Messaging).

---

## 2. Unbreakable Architectural Invariants

As an AI assistant working on SUGID, you MUST strictly adhere to these 7 core principles:

1. **Zero-Trust Role Authority:**  
   NEVER determine a user's permissions from local storage, client cookies, or user-supplied role parameters. ALWAYS verify the role against `/users/{uid}` in Cloud Firestore or cryptographically signed Firebase Custom Claims.
2. **Strict RBAC Collection Protection:**  
   - Citizens can ONLY create incidents with `status: 'Pending'`.
   - Citizens CANNOT alter `status`, `priority`, or `assignedAgency`.
   - Only users with verified role `'dispatcher'` or `'admin'` can transition incident lifecycle states.
3. **Data Model Immutability:**  
   Every model (`UserModel`, `IncidentModel`, `AdvisoryModel`) must be an immutable Dart class with `final` fields, null-safe deserialization (`fromMap`), serialization (`toMap`), and a `copyWith` method.
4. **State Management Uniformity:**  
   Use **Provider** (`ChangeNotifierProvider`, `MultiProvider`). Do NOT introduce Riverpod, Bloc, Redux, or GetX without explicit user approval.
5. **No Blind Greenfield Rewrites:**  
   Respect existing code, directory structures, and established patterns. Check active files before proposing edits.
6. **No Fake Tests or Fabricated Results:**  
   Report empirical test results honestly. If a toolchain command fails or cannot be executed (e.g., missing SDK), document it truthfully rather than claiming tests passed.
7. **Secrets Isolation:**  
   NEVER write, commit, or log Firebase service account keys, private API keys, or citizen phone numbers.

---

## 3. Directory Layout & Mental Model Cheatsheet

```
lib/
├── config/       # Routes, themes, Iloilo City constants & hotlines
├── models/       # UserModel, IncidentModel, AdvisoryModel, AgencyModel
├── services/     # AuthService, IncidentService, StorageService, LocationService
├── providers/    # AuthProvider, IncidentProvider, AdvisoryProvider
├── screens/      # HomeScreen, ReportScreen, DispatcherDashboard, AdminDashboard
└── widgets/      # Common badges, LiveIncidentMap, PhotoUploader
```

---

## 4. Key Collections & Domain Entity Reference

| Firestore Collection | Key Identifier | Crucial Fields | Access Scope |
| :--- | :--- | :--- | :--- |
| `/users/{uid}` | `auth.uid` | `email`, `fullName`, `phoneNumber`, `role`, `department`, `barangay` | Private to owner; staff profiles visible to dispatch/admin |
| `/incidents/{id}` | Auto-ID | `category`, `description`, `photoUrl`, `latitude`, `longitude`, `status`, `priority`, `assignedAgency`, `statusHistory` | Publicly viewable (sanitized); writes restricted by RBAC |
| `/advisories/{id}` | Auto-ID | `title`, `content`, `severity`, `targetBarangays`, `publishedAt`, `isActive` | Public read; Admin write |
| `/agencies/{id}` | Custom ID | `name`, `shortName`, `primaryCategory`, `contactHotline` | Public read; Admin write |

---

## 5. Incident Lifecycle & Priority Rules

```
Pending ──(Dispatcher Verifies)──► Verified ──(Assigns Agency)──► Dispatched ──(On Scene)──► InProgress ──(Emergency Cleared)──► Resolved
   │
   └──(Prank/Duplicate)──► Rejected
```

- **Priority Auto-Calculation:**
  - `Category == 'Fire'` &rarr; `Priority.high`
  - `Category == 'Flood' && isSevere` &rarr; `Priority.high`
  - All other categories default to `Priority.standard` until escalated by Dispatcher.

---

## 6. Development & Verification Commands

When the host environment Flutter SDK is configured:

```bash
# Analyze code for static errors, lints, and type safety
flutter analyze

# Execute all unit and widget tests
flutter test

# Run local Flutter Web development server with hot reload
flutter run -d chrome

# Launch local Firebase Emulators (Auth, Firestore, Storage)
firebase emulators:start --only auth,firestore,storage
```

---

## 7. Common Gotchas & Avoidance Strategies

- **Gotcha 1: Web Geolocation HTTPS Requirement:**  
  HTML5 Geolocation requires a secure context (`https://` or `localhost`). In production, ensure custom domains enforce HTTPS.
- **Gotcha 2: Web Image Picker Formats:**  
  Flutter Web returns image bytes via `pickedFile.readAsBytes()`. Do not use `dart:io` `File` paths on web; use in-memory byte arrays.
- **Gotcha 3: Firestore Composite Index Links:**  
  When testing complex queries (e.g., ordering by `priority` and filtering by `status`), Firestore returns an error containing a direct URL to generate the required index in Google Cloud Console. Click that link or add the index to `firestore.indexes.json`.
