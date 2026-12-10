# SUGID — Authentication & Authorization Architecture

> **Document Version:** 1.0.0  
> **Status:** Auth Specification & Security Policy  
> **Primary Service:** `lib/services/auth_service.dart`  
> **Primary Model:** `lib/models/user_model.dart`  

---

## 1. Authentication Strategy Overview

SUGID enforces dual-tier authentication tailored to user personas:
1. **Citizens:** Flexibility-focused authentication supporting both **Phone OTP** (common in the Philippines for mobile verification) and **Email/Password**.
2. **LGU Staff & Administrators:** High-assurance **Email/Password** authentication with backend-verified role gating against Firestore `/users/{uid}`. Client-side self-assignment of roles is strictly prohibited.

```mermaid
graph TD
    AuthMethod["Authentication Method"] -->|Citizen| CitAuth["Phone OTP or Email/Password"]
    AuthMethod -->|LGU Staff / Admin| StaffAuth["Official LGU Email & Password"]

    CitAuth --> TokenGen["Firebase Auth issues JWT Token (UID)"]
    StaffAuth --> TokenGen

    TokenGen --> FetchProfile["Fetch /users/{uid} from Cloud Firestore"]
    FetchProfile --> VerifyRole{"Check document 'role' field"}

    VerifyRole -->|'citizen'| CitSession["Establish Citizen Session<br/>Access /report, /profile, public feed"]
    VerifyRole -->|'dispatcher'| DispSession["Establish Dispatcher Session<br/>Access /dispatcher/dashboard"]
    VerifyRole -->|'admin'| AdminSession["Establish Administrator Session<br/>Access /admin/dashboard"]
    VerifyRole -->|Missing / Corrupted| Revoke["Log Error & Force Logout<br/>Display 'Unauthorized Access'"]

    style VerifyRole fill:#f59e0b,stroke:#d97706,stroke-width:2px,color:#000
    style DispSession fill:#0284c7,stroke:#0369a1,stroke-width:2px,color:#fff
    style AdminSession fill:#7c3aed,stroke:#6d28d9,stroke-width:2px,color:#fff
```

---

## 2. Route Protection & Navigation Guard Architecture

### 2.1 Route Mapping & Access Permissions
| Route | Component | Access Restriction | Unauthorized Redirect Target |
| :--- | :--- | :--- | :--- |
| `/` | `HomeScreen` | Public | None |
| `/citizen/login` | `CitizenLoginScreen` | Unauthenticated | Redirects to `/` if logged in as citizen |
| `/citizen/signup` | `CitizenSignupScreen`| Unauthenticated | Redirects to `/` if logged in as citizen |
| `/login` | `AdminLoginScreen` | Unauthenticated | Redirects to `/dispatcher/dashboard` or `/admin/dashboard` |
| `/portal/login` | `AdminLoginScreen` | Unauthenticated | Canonical alias for `/login` |
| `/report` | `ReportScreen` | Authenticated (`citizen`) | `/citizen/login?redirect=/report` |
| `/profile` | `ProfileScreen` | Authenticated | `/citizen/login` |
| `/dispatcher/dashboard` | `DispatcherDashboard`| Authenticated (`dispatcher`, `admin`) | `/portal/login` |
| `/admin/dashboard` | `AdminDashboard` | Authenticated (`admin`) | `/portal/login` |

### 2.2 Frontend Route Guard Logic Pattern
```dart
String? guardRoute(BuildContext context, String targetRoute) {
  final authProvider = Provider.of<AuthProvider>(context, listen: false);
  final user = authProvider.currentUser;
  final role = authProvider.userRole;

  // 1. Unauthenticated checks for protected routes
  if (user == null) {
    if (targetRoute.startsWith('/admin') || targetRoute.startsWith('/dispatcher')) {
      return '/portal/login';
    }
    if (targetRoute == '/report' || targetRoute == '/profile') {
      return '/citizen/login';
    }
    return null; // Public routes allowed
  }

  // 2. Authenticated role boundaries
  if (targetRoute.startsWith('/admin') && role != 'admin') {
    return role == 'dispatcher' ? '/dispatcher/dashboard' : '/';
  }
  if (targetRoute.startsWith('/dispatcher') && (role != 'dispatcher' && role != 'admin')) {
    return '/';
  }

  return null; // Access granted
}
```

---

## 3. AuthService Contract & Concrete Method Specifications

The primary authentication service `lib/services/auth_service.dart` must fulfill the following contract:

```dart
abstract class IAuthService {
  /// Emits whenever Firebase user session changes (sign in, sign out, token refresh).
  Stream<User?> get authStateChanges;

  /// Returns the current Firebase Authentication User object.
  User? get currentUser;

  /// Retrieves the verified system role ('citizen', 'dispatcher', 'admin') from Firestore.
  Future<String?> getUserRole(String uid);

  /// Authenticates using email and password.
  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  });

  /// Initiates Phone Number verification and sends SMS OTP code.
  Future<void> sendPhoneOTP({
    required String phoneNumber,
    required Function(PhoneAuthCredential) onVerificationCompleted,
    required Function(FirebaseAuthException) onVerificationFailed,
    required Function(String verificationId, int? resendToken) onCodeSent,
    required Function(String verificationId) onCodeAutoRetrievalTimeout,
  });

  /// Verifies the 6-digit OTP code received via SMS.
  Future<UserCredential> verifyPhoneOTP({
    required String verificationId,
    required String smsCode,
  });

  /// Registers a new citizen and establishes their /users/{uid} document in Firestore.
  Future<UserCredential> signUpCitizen({
    required String email,
    required String password,
    required String fullName,
    required String phoneNumber,
    required String barangay,
    String? emergencyContactName,
    String? emergencyContactPhone,
  });

  /// Sends a password reset email via Firebase Authentication.
  Future<void> resetPassword(String email);

  /// Terminates user session and clears local cached credentials.
  Future<void> signOut();
}
```

---

## 4. Account Lifecycle & Security Enforcement

### 4.1 Citizen Registration Workflow
1. User provides Full Name, Email, Password, Mobile Number, and selects their Barangay within Iloilo City (e.g., *Jaro*, *Mandurriao*, *La Paz*, *City Proper*, *Molo*, *Arevalo*, *Lapuz*).
2. Firebase Authentication creates the account credential (`createUserWithEmailAndPassword`).
3. Immediate post-creation step writes the initial profile document to `/users/{user.uid}`:
   - `role` is hardcoded to `'citizen'`.
   - `createdAt` and `updatedAt` set via `FieldValue.serverTimestamp()`.
   - `isActive` initialized to `true`.
4. If the Firestore document write fails, the Auth account is deleted or rolled back to prevent orphaned credentials.

### 4.2 LGU Staff & Administrator Account Provisioning
- To prevent privilege escalation, **staff accounts are never registered through the public signup screen**.
- Staff accounts are provisioned exclusively by authenticated Administrators from `/admin/dashboard` or through Firebase Admin SDK in trusted Cloud Functions.
- New staff documents in `/users/{uid}` specify `department` (`'CDRRMO'`, `'BFP'`, `'PNP'`) and `role` (`'dispatcher'` or `'admin'`).

### 4.3 Password Recovery Policy
- Triggered from `/forgot-password` or `/login`.
- Calls `FirebaseAuth.instance.sendPasswordResetEmail(email: email)`.
- UI feedback is generic: *"If an account exists with this email, a password reset link has been dispatched."* This mitigates email enumeration and reconnaissance attacks.

---

## 5. Security Rules for User Documents (`firestore.rules`)

To enforce zero-trust role isolation at the database level:

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    
    // Helper function to check if caller is authenticated
    function isAuthenticated() {
      return request.auth != null;
    }
    
    // Helper function to fetch the caller's role from their user document
    function getUserRole() {
      return get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role;
    }

    match /users/{userId} {
      // Users can read their own profile; Dispatchers & Admins can read staff profiles
      allow read: if isAuthenticated() && (request.auth.uid == userId || getUserRole() in ['dispatcher', 'admin']);
      
      // Citizens can create their initial profile ONLY with role == 'citizen'
      allow create: if isAuthenticated() && request.auth.uid == userId 
                    && request.resource.data.role == 'citizen'
                    && request.resource.data.uid == userId;

      // Users can update personal info (name, emergency contacts), but CANNOT alter 'role' or 'uid'
      allow update: if isAuthenticated() && (
        (request.auth.uid == userId && request.resource.data.role == resource.data.role) ||
        getUserRole() == 'admin'
      );

      // Only administrators can delete user accounts
      allow delete: if isAuthenticated() && getUserRole() == 'admin';
    }
  }
}
```
