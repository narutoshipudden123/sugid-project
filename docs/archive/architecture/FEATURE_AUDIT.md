# SUGID — Comprehensive Feature Implementation Audit

> [!WARNING]
> **Superseded on 2026-12-03 by `docs/DEVELOPMENT_STATUS.md`.** This file is historical. It describes features as unimplemented and the toolchain as missing; neither is true now. Do not use this file as a source of truth.

> **Document Version:** 1.0.0  
> **Audit Date:** October 19, 2026  
> **Status Classification:** Baseline Feature Audit & Readiness Evaluation  

---

## 1. Audit Methodology & Status Classifications

Every intended feature of SUGID has been evaluated against the physical repository state and architectural design requirements using the following standard classifications:

- **`[CONFIRMED IN CODE]`**: The feature implementation and unit tests physically exist in the repository and were verified by inspecting source files.
- **`[INTENDED SPECIFICATION]`**: Detailed architectural design, UI mockups, and service contracts are documented, but physical source files are pending initial implementation.
- **`[ENVIRONMENT BLOCKER]`**: Feature verification or execution is blocked by external toolchain prerequisites (e.g. Flutter SDK PATH).
- **`[ARCHITECTURAL GAP]`**: A required feature or sub-workflow where previous documentation was ambiguous or missing and has now been formalized.

---

## 2. Citizen Experience & Public Safety Features

| Feature ID | Feature Name | Description & Specification | Status | Gap Analysis & Implementation Notes |
| :--- | :--- | :--- | :--- | :--- |
| **CIT-01** | **Structured Incident Reporting** | Form capturing Category (`Fire`, `Flood`, `Accident`, `Hazard`), narrative description ($\ge 10$ chars), and timestamp. | `[INTENDED SPECIFICATION]` | Form state and validation rules defined in `PROJECT_STRUCTURE.md`. Requires `lib/screens/report/report_screen.dart`. |
| **CIT-02** | **GPS Coordinate Pinning** | Automatic HTML5 Geolocation API capture with manual draggable map pin fallback for precise incident placement. | `[INTENDED SPECIFICATION]` | Requires browser permission handling and geolocation fallback to central Iloilo City coordinates (`10.7202° N, 122.5621° E`). |
| **CIT-03** | **Photo Evidence Upload** | Attachment of photo with client-side compression, format validation (JPEG/PNG/WebP), and size constraint ($\le 5\text{MB}$). | `[INTENDED SPECIFICATION]` | Requires `lib/services/storage_service.dart` with client-side canvas resizing before Firebase Storage upload. |
| **CIT-04** | **Public Incident Feed** | Read-only real-time stream of verified public incidents across Iloilo City with sensitive citizen PII sanitized. | `[INTENDED SPECIFICATION]` | Query filter: `status in ['Verified', 'Dispatched', 'InProgress']`. Citizens' personal phone numbers scrubbed from view. |
| **CIT-05** | **Incident Status Tracking** | Dedicated view showing the live lifecycle timeline (`Pending` &rarr; `Verified` &rarr; `Dispatched` &rarr; `Resolved`). | `[INTENDED SPECIFICATION]` | Requires `lib/screens/citizen/incident_detail_screen.dart` with Firestore snapshot stream on `/incidents/{id}`. |
| **CIT-06** | **Emergency Hotlines** | Direct one-tap directory for CDRRMO (033-333-2333), BFP Iloilo (033-337-3011), ICER, PNP, and Red Cross. | `[INTENDED SPECIFICATION]` | Static constants defined in `lib/config/constants.dart`; usable immediately without network connectivity. |
| **CIT-07** | **Citizen Profile & Emergency Contacts** | Ability to update home barangay and specify emergency contact name/phone. | `[INTENDED SPECIFICATION]` | Backed by Firestore `/users/{uid}`. Requires `lib/screens/citizen/profile_screen.dart`. |

---

## 3. Dispatcher & Emergency Operations Center (EOC) Features

| Feature ID | Feature Name | Description & Specification | Status | Gap Analysis & Implementation Notes |
| :--- | :--- | :--- | :--- | :--- |
| **DSP-01** | **Real-time Incident Queue** | Tabular list of active incidents auto-refreshing via Firestore real-time snapshot listeners with audio alert on new arrivals. | `[INTENDED SPECIFICATION]` | Audio chime using Web Audio API / HTML5 Audio on new `Pending` incident snapshot. |
| **DSP-02** | **Spatial Live Map** | Interactive web map rendering incidents as pins color-coded by category and status with clustered markers. | `[INTENDED SPECIFICATION]` | Requires Google Maps Flutter Web or Leaflet/Flutter Map integration with custom SVG markers. |
| **DSP-03** | **Verification Workflow** | Dispatcher modal to inspect photo evidence, verify authenticity, and promote incident from `Pending` to `Verified` or `Rejected`. | `[INTENDED SPECIFICATION]` | Rejection mandates recording a reason (e.g. duplicate, prank, or resolved). |
| **DSP-04** | **Priority Triage Controls** | Override or confirm automatic priority assignment (`Standard`, `High`, `Urgent`). | `[INTENDED SPECIFICATION]` | Fires and major flash floods default to `High`; can be escalated to `Urgent` if casualties are reported. |
| **DSP-05** | **Agency Assignment & Dispatch** | Select primary responding agency (`BFP`, `PNP`, `CDRRMO`, `ICER`) and update status to `Dispatched`. | `[INTENDED SPECIFICATION]` | Updates `/incidents/{id}` with `assignedAgency` and logs transition in `statusHistory`. |
| **DSP-06** | **Resolution & Post-Incident Logging** | Complete incident record with `resolutionNotes` when response is concluded, transitioning status to `Resolved`. | `[INTENDED SPECIFICATION]` | Archived incidents remain accessible for historical and statistical analysis. |

---

## 4. Administration & Public Advisory Features

| Feature ID | Feature Name | Description & Specification | Status | Gap Analysis & Implementation Notes |
| :--- | :--- | :--- | :--- | :--- |
| **ADM-01** | **Staff Account Provisioning** | Interface for Admins to create authorized dispatcher accounts with assigned department. | `[INTENDED SPECIFICATION]` | To prevent self-registration, must use secondary Firebase App instance or Cloud Functions to create Auth users. |
| **ADM-02** | **Role & Access Management** | Update staff permissions (`dispatcher`, `admin`) and activate/suspend accounts. | `[INTENDED SPECIFICATION]` | Mutates `/users/{uid}.isActive` and `/users/{uid}.role` under admin-only security rule. |
| **ADM-03** | **Public Safety Advisories** | Form to compose, preview, and broadcast city-wide or barangay-specific emergency alerts. | `[INTENDED SPECIFICATION]` | Backed by `/advisories/{id}` with real-time banner display on `HomeScreen`. |
| **ADM-04** | **Operational Analytics** | Summary metrics: total incidents by category, average triage time, and heatmaps by district. | `[INTENDED SPECIFICATION]` | Aggregation queries or client-side reduction over active/resolved incident documents. |

---

## 5. Verification & Testing Audit

| Test Suite / Command | Tool Executed | Result | Impact & Analysis |
| :--- | :--- | :--- | :--- |
| **Static Code Analysis** | `flutter analyze` | `CommandNotFoundException` (Exit Code 1) | Blocked: Flutter SDK is not installed in the host system's `PATH`. |
| **Unit Test Suite** | `flutter test` | `CommandNotFoundException` (Exit Code 1) | Blocked: Unit tests cannot be run until Flutter SDK is provisioned. |
| **Repository Git History** | `git status` | `fatal: not a git repository` (Exit Code 1) | Workspace is clean directory; requires `git init`. |
| **Firebase CLI Tooling** | `firebase-tools` | `firebase-tools@15.29.0` (Global npm) | Confirmed available: ready for Firebase emulators and deployment. |
| **Node.js Environment** | `node -v` / `npm -v` | `npm@11.1.0` active | Confirmed available: supports frontend builds and emulator hosting. |
