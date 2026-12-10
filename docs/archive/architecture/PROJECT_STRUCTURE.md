# SUGID — Project Structure & Routing Architecture

> **Document Version:** 1.0.0  
> **Status:** Intended Layout Specification & Route Mapping  
> **Directory Root:** `c:\Users\TO GOD BE THE GLORY\Desktop\adiance web`  

---

## 1. Directory Tree & Modular Organization

The architectural layout for the SUGID Flutter Web platform follows clean separation of concerns, isolating data models, presentation screens, reactive state providers, and external Firebase services.

```
adiance web/
├── docs/
│   └── architecture/
│       ├── SYSTEM_CONTEXT.md
│       ├── ARCHITECTURE.md
│       ├── PROJECT_STRUCTURE.md
│       ├── DATA_MODEL.md
│       ├── AUTHENTICATION_AND_AUTHORIZATION.md
│       ├── FEATURE_AUDIT.md
│       ├── SECURITY_AUDIT.md
│       ├── KNOWN_ISSUES.md
│       └── AI_DEVELOPER_GUIDE.md
├── lib/
│   ├── main.dart                          # Application entry point & Provider registration
│   ├── firebase_options.dart              # Generated Firebase configuration
│   ├── config/
│   │   ├── routes.dart                    # Route definitions, generator, and navigation guards
│   │   ├── theme.dart                     # Color tokens, typography, and component themes
│   │   └── constants.dart                 # Incident categories, statuses, emergency hotlines
│   ├── models/
│   │   ├── user_model.dart                # User profile entity & serialization
│   │   ├── incident_model.dart            # Incident report entity & priority calculations
│   │   ├── advisory_model.dart            # Public safety advisory entity
│   │   └── agency_model.dart              # First-responder agency entity
│   ├── services/
│   │   ├── auth_service.dart              # Firebase Auth & Firestore user profile operations
│   │   ├── incident_service.dart          # Firestore incident CRUD & real-time streams
│   │   ├── storage_service.dart           # Firebase Storage upload & image compression
│   │   ├── location_service.dart          # Geolocation & reverse geocoding
│   │   └── advisory_service.dart          # Advisory publishing & subscriptions
│   ├── providers/
│   │   ├── auth_provider.dart             # Session state, user roles, authentication actions
│   │   ├── incident_provider.dart         # Active incident queue, filter state, triage actions
│   │   └── advisory_provider.dart         # Advisories list and active alerts
│   ├── screens/
│   │   ├── home/
│   │   │   └── home_screen.dart           # Public incident feed & quick emergency actions
│   │   ├── auth/
│   │   │   ├── citizen_login_screen.dart  # Phone OTP & Email login for citizens
│   │   │   ├── citizen_signup_screen.dart # Citizen registration with Iloilo barangay selection
│   │   │   ├── admin_login_screen.dart    # LGU staff / Administrator credential portal
│   │   │   └── forgot_password_screen.dart# Password reset request screen
│   │   ├── report/
│   │   │   └── report_screen.dart         # Incident report submission form & GPS capture
│   │   ├── citizen/
│   │   │   ├── incident_detail_screen.dart# Citizen view of specific incident status timeline
│   │   │   └── profile_screen.dart        # Citizen profile & emergency contact management
│   │   ├── dispatcher/
│   │   │   └── dispatcher_dashboard.dart  # EOC command console, live map, and triage queue
│   │   └── admin/
│   │       └── admin_dashboard.dart       # Personnel management & advisory publishing
│   └── widgets/
│       ├── common/
│       │   ├── app_nav_bar.dart           # Responsive top header & navigation links
│       │   ├── status_badge.dart          # Color-coded incident status chip
│       │   ├── priority_badge.dart        # Priority indicator (Standard, High, Urgent)
│       │   └── error_dialog.dart          # Standardized error presentation modal
│       ├── map/
│       │   └── live_incident_map.dart     # Spatial map widget with incident coordinate pins
│       └── report/
│           ├── category_selector.dart     # Icon-driven emergency category picker
│           └── photo_uploader.dart        # Image picker, compression preview, and removal
├── web/
│   ├── index.html                         # Web shell, meta tags, and script loaders
│   ├── manifest.json                      # PWA manifest
│   └── favicon.png                        # Application icon
├── test/
│   ├── models/
│   │   ├── user_model_test.dart           # Serialization & deserialization unit tests
│   │   └── incident_model_test.dart       # Priority logic & model validation unit tests
│   ├── services/
│   │   └── auth_service_test.dart         # Mocked authentication tests
│   └── providers/
│       └── auth_provider_test.dart        # State notification unit tests
├── firebase.json                          # Firebase hosting, rules, and emulator configuration
├── firestore.rules                        # Cloud Firestore security rules
├── storage.rules                          # Cloud Storage security rules
├── firestore.indexes.json                 # Composite query index definitions
└── pubspec.yaml                           # Dependencies, assets, and Flutter SDK configuration
```

---

## 2. Complete Application Routing Matrix

| Route Path | Screen Component | Required Role / Guard | Purpose & Functionality |
| :--- | :--- | :--- | :--- |
| `/` | `HomeScreen` | Public (Unauthenticated or Authenticated) | Displays public incident awareness feed, emergency hotline directory, and report CTA. |
| `/login` | `AdminLoginScreen` | Public (Redirects if logged in) | LGU Staff & Administrator portal login. |
| `/portal/login` | `AdminLoginScreen` | Public (Redirects if logged in) | Canonical alias for `/login`. |
| `/citizen/login` | `CitizenLoginScreen` | Public (Redirects if logged in) | Citizen login via Phone OTP or Email/Password. |
| `/citizen/signup` | `CitizenSignupScreen` | Public (Redirects if logged in) | Citizen onboarding; collects name, phone, barangay, emergency contact. |
| `/forgot-password`| `ForgotPasswordScreen`| Public | Initiates Firebase Auth password reset email. |
| `/report` | `ReportScreen` | Authenticated (`citizen`) | Emergency incident submission screen with category, photo, GPS, and notes. |
| `/incident/:id` | `IncidentDetailScreen`| Authenticated (Permitted user) | Live tracking screen showing status timeline and responder notes. |
| `/profile` | `ProfileScreen` | Authenticated | User profile management and emergency contact update. |
| `/dispatcher/dashboard` | `DispatcherDashboard`| Authenticated (`role: dispatcher` or `admin`) | Emergency Operations Center live map, intake queue, triage, and agency dispatch. |
| `/admin/dashboard` | `AdminDashboard` | Authenticated (`role: admin`) | Personnel account provisioning, role adjustments, advisory broadcast console. |

---

## 3. End-to-End Request & State Execution Trace

When a citizen submits an emergency incident:

1. **User Interaction (`ReportScreen`):**
   - Citizen selects category (e.g. *Fire*), enters description, clicks "Use My Current Location", and selects an image from camera/gallery.
   - Clicks "Submit Emergency Report".
2. **Form Validation:**
   - Client validates category presence, description character count ($\ge 10$), and image format/size ($\le 5\text{MB}$).
3. **State Action (`IncidentProvider.submitIncident(...)`):**
   - Sets `isSubmitting = true`, calls `notifyListeners()`, causing UI to render an active submission spinner.
4. **Service & Storage Operation (`StorageService.uploadIncidentImage(...)`):**
   - Uploads compressed image bytes to Cloud Storage path `/incidents/{tempIncidentId}/evidence.jpg`.
   - Returns public/authenticated download URL.
5. **Database Operation (`IncidentService.createIncident(...)`):**
   - Computes initial priority using business rules (e.g., category *Fire* evaluates to `Priority.high`).
   - Packages `IncidentModel` and executes `firestore.collection('incidents').add(model.toMap())`.
6. **Backend Real-time Propagation:**
   - Cloud Firestore executes security rules check (`firestore.rules`).
   - If valid, write commits. Realtime snapshot listeners on dispatcher consoles trigger instantly.
7. **UI Feedback (`ReportScreen`):**
   - Provider sets `isSubmitting = false`, clears form, and navigates citizen to `/incident/{newId}` with a success notification.

---

## 4. Source of Truth Matrix

| Artifact | Existing in Repo | Target Intended State | Status |
| :--- | :--- | :--- | :--- |
| `docs/architecture/*` | Created | 9 Complete Architectural Deliverables | **Active** |
| `lib/main.dart` | Missing | Entrypoint registering Provider & Firebase | Specification Complete |
| `lib/config/routes.dart` | Missing | Declarative router with role-based guards | Specification Complete |
| `lib/models/user_model.dart` | Missing | Null-safe user model with role deserialization | Specification Complete |
| `lib/models/incident_model.dart` | Missing | Incident entity with priority calculator | Specification Complete |
| `lib/services/auth_service.dart` | Missing | Firebase Auth + Firestore profile service | Specification Complete |
| `lib/services/incident_service.dart` | Missing | Real-time incident CRUD service | Specification Complete |
| `firestore.rules` | Missing | Zero-trust RBAC database security rules | Specification Complete |
| `pubspec.yaml` | Missing | Flutter web manifest with Provider & Firebase | Specification Complete |
