# SUGID — Application Architecture & Component Design

> **Document Version:** 1.0.0  
> **Status:** Intended Architecture Baseline & Service Specification  
> **Target Framework:** Flutter Web (Dart) + Firebase Cloud Infrastructure  

---

## 1. High-Level System Architecture

SUGID is structured as a client-centric single-page application (SPA) built with **Flutter Web**, communicating directly with **Google Firebase** managed cloud services through official Google Firebase Dart SDKs.

```mermaid
graph TB
    subgraph ClientLayer["Frontend Client (Flutter Web)"]
        UI["Presentation Layer<br/>(Screens, Dialogs, Custom Widgets)"]
        State["State Management Layer<br/>(Provider: AuthProvider, IncidentProvider, AdvisoryProvider)"]
        Services["Service Facade Layer<br/>(AuthService, IncidentService, StorageService, LocationService)"]
    end

    subgraph SecurityBoundary["Zero-Trust Security Controls"]
        AuthRules["Firebase Auth Guards & Token Claims"]
        DBSecurity["Cloud Firestore Security Rules (/users, /incidents)"]
        StorageSecurity["Cloud Storage Security Rules (/incidents/{id}/...)"]
    end

    subgraph FirebaseLayer["Backend Services (Google Firebase)"]
        FAuth["Firebase Authentication<br/>(Email/Password, Phone OTP)"]
        Firestore["Cloud Firestore<br/>(Realtime NoSQL Database)"]
        FStorage["Firebase Cloud Storage<br/>(Incident Images / Media)"]
        FCM["Firebase Cloud Messaging<br/>(Advisories & Dispatch Alerts)"]
    end

    UI --> State
    State --> Services
    Services --> SecurityBoundary
    SecurityBoundary --> FirebaseLayer

    style ClientLayer fill:#1e293b,stroke:#3b82f6,stroke-width:2px,color:#f8fafc
    style SecurityBoundary fill:#7f1d1d,stroke:#ef4444,stroke-width:2px,color:#fef2f2
    style FirebaseLayer fill:#14532d,stroke:#22c55e,stroke-width:2px,color:#f0fdf4
```

---

## 2. Layered Component Responsibilities

### 2.1 Presentation Layer (`lib/screens/`, `lib/widgets/`)
- **Responsive Layout Engine:** Adapts between mobile touch screens (citizens reporting from mobile web browsers) and multi-column wide-screen desktop displays (EOC dispatchers monitoring the live spatial map).
- **Presentation Widgets:** Reusable, isolated UI components (e.g. `IncidentCard`, `StatusBadge`, `EmergencyCallButton`, `LiveIncidentMap`, `PhotoUploader`).
- **Zero Business Logic In UI:** UI widgets observe state via `context.watch<T>()` or `Consumer<T>` and delegate actions to Providers via `context.read<T>()`.

### 2.2 State Management Layer (`lib/providers/`)
Built strictly with Flutter's standard **Provider** (`ChangeNotifierProvider`, `MultiProvider`):
- `AuthProvider`: Holds the authenticated user session, current user profile document, role flags (`isCitizen`, `isDispatcher`, `isAdmin`), and exposes login/logout/signup dispatchers.
- `IncidentProvider`: Manages incoming incident stream subscriptions, spatial filtering (by barangay or district), active incident queue, and triage mutations.
- `AdvisoryProvider`: Manages the real-time active advisories feed and administrative publishing workflows.

### 2.3 Service Layer (`lib/services/`)
- Encapsulates all third-party SDK calls and external API interactions.
- Handles data serialization/deserialization between raw Firebase JSON maps and immutable Dart data models.
- Standardizes error mapping (converting `FirebaseAuthException` and `FirebaseException` into human-readable, domain-specific failure messages).

---

## 3. Detailed Data Flow & Interaction Workflows

### 3.1 Authentication & Role-Based Navigation Architecture
```mermaid
flowchart TD
    Start["User visits application URL"] --> CheckAuth{"Is Firebase User authenticated?"}
    
    CheckAuth -- No --> PublicRoutes{"Requested Route?"}
    PublicRoutes -- "/" --> HomeScreen["HomeScreen (Public Feed & Hotlines)"]
    PublicRoutes -- "/citizen/login" --> CitizenLogin["CitizenLoginScreen (Phone OTP / Email)"]
    PublicRoutes -- "/citizen/signup" --> CitizenSignup["CitizenSignupScreen (Registration)"]
    PublicRoutes -- "/login" or "/portal/login" --> AdminLogin["LGU Staff / Admin Login Screen"]
    PublicRoutes -- Protected Route --> RedirectLogin["Redirect to /citizen/login or /portal/login"]

    CheckAuth -- Yes --> FetchProfile["Fetch Firestore Document: /users/{uid}"]
    FetchProfile --> RoleCheck{"Determine Profile Role"}
    
    RoleCheck -- "citizen" --> CitizenDashboard["HomeScreen or /profile or /report"]
    RoleCheck -- "dispatcher" --> DispatcherDash["/dispatcher/dashboard (EOC Live Map & Queue)"]
    RoleCheck -- "admin" --> AdminDash["/admin/dashboard (Staff & Advisory Mgmt)"]
    RoleCheck -- "Missing / Disabled" --> AccessDenied["Display Unauthorized Notice & Sign Out"]

    style RoleCheck fill:#f59e0b,stroke:#d97706,stroke-width:2px,color:#000
    style DispatcherDash fill:#0284c7,stroke:#0369a1,stroke-width:2px,color:#fff
    style AdminDash fill:#7c3aed,stroke:#6d28d9,stroke-width:2px,color:#fff
```

### 3.2 Real-Time Spatial Dispatch Pipeline
```mermaid
sequenceDiagram
    autonumber
    participant DB as Cloud Firestore (/incidents)
    participant Svc as IncidentService
    participant Prov as IncidentProvider
    participant UI as DispatcherDashboardScreen
    participant Map as LiveMapWidget
    actor D as EOC Dispatcher

    UI->>Prov: initializeStream()
    Prov->>Svc: listenToActiveIncidents()
    Svc->>DB: Stream queries (status != 'Resolved' orderBy createdAt desc)
    DB-->>Svc: Realtime QuerySnapshot
    Svc-->>Prov: Stream of List<IncidentModel>
    Prov-->>UI: notifyListeners()
    UI->>Map: Update spatial markers & clustering
    UI-->>D: Display pending incident badge & play audio alert

    D->>UI: Selects incident card
    UI->>Prov: selectIncident(incidentId)
    D->>UI: Clicks "Verify Incident" -> sets Priority to "High" -> Assigns "BFP Iloilo"
    UI->>Prov: updateIncidentTriage(id, status: Dispatched, agency: BFP)
    Prov->>Svc: updateTriage(id, updates)
    Svc->>DB: Firestore updateDocument(/incidents/{id})
    DB-->>All: Emits updated document to all active listeners
```

---

## 4. Cross-Cutting Architectural Invariants

1. **Zero-Trust Role Enforcement:** Client navigation guards prevent accidental viewing of privileged routes, but **Cloud Firestore Security Rules** are the ultimate authorization authority. A compromised client cannot read or write to `/users` or update `/incidents` without matching security rule criteria.
2. **Immutable Data Models:** All domain models (`UserModel`, `IncidentModel`, `AdvisoryModel`) are declared with final fields, null-safe constructors, and `copyWith()` methods to guarantee unidirectional state flow.
3. **Optimized Spatial Querying:** Incidents store both individual `latitude` / `longitude` (for standard map widgets) and Firestore `GeoPoint` coordinates to allow bounding-box and radius queries.
4. **Resilient Network Handling:** Web clients handle intermittent mobile data connections gracefully through Firestore's built-in offline cache and UI-level reconnection indicators.
