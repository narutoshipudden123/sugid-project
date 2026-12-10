# SUGID

SUGID is a Flutter emergency incident reporting and dispatch coordination app.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Try the citizen app and staff portal

From the Flutter project directory, run:

```powershell
flutter run -d chrome --web-port 8766
```

Open the mobile-first citizen experience at `http://localhost:8766/#/citizen`
and the staff sign-in portal at `http://localhost:8766/#/staff`. The root page
lets you choose either portal. The citizen experience can also be opened at
mobile browser width for a mobile-oriented preview.

This workspace currently has a Flutter web target, not configured Android/iOS
application projects. The citizen route is therefore a mobile-first browser
preview, not yet an installable phone app.

## Authentication and demo status

The citizen account flow uses Firebase Phone Authentication to verify a
number during registration, then links a password credential so returning
citizens can sign in with their phone number and password without an SMS
on every login. The password is managed by Firebase Authentication; the
app does not store it. Firebase stores a generated, non-deliverable email
alias internally because Firebase does not provide phone-number/password
sign-in directly. Password recovery re-verifies the phone number.

The web app must have Phone and Email/Password providers enabled in Firebase
Authentication, and its deployed domain must be authorized. Firebase web
phone auth also requires reCAPTCHA and is subject to Firebase region and
SMS quota restrictions. For development without real SMS charges, configure a
fictional phone number and verification code in the Firebase Authentication
Phone provider settings and use that number in the citizen account flow. This
workspace currently contains web configuration only; native phone-auth setup
has not been added.

The separate UniSMS OTP endpoint in `serve.js` is not connected to citizen
authentication and does not establish a Firebase session. Citizen registration
and password recovery use Firebase Phone Authentication; never treat a code
from a separate client or endpoint as proof for a Firebase citizen account.
The endpoint requires `UNISMS_API_KEY` through the server process environment;
never place the key in Flutter code or web assets.

## Incident map and location accuracy

The incident location picker uses the interactive Mapbox Maps SDK, not a
static map image. Users can pan and zoom, tap the map to set a location, search
for a place, and request the device's current location. Search uses the Mapbox
Search Box suggest-and-retrieve flow so a selected result supplies its
coordinates; the marker remains attached to those coordinates while the map is
panned. Search and map tiles require an internet connection. If search is
unavailable or does not find a subdivision, users can still pan and tap the
map to choose the incident location.

The citizen report form requires an incident category, a deliberately selected
map location, and a short description. The signed-in profile supplies the
reporter's name and phone number. Incident date/time, barangay, and a photo are
optional. Search results and reverse-geocoded addresses are best-effort hints:
users should verify the pin and add a nearby landmark when useful. Device
location requires permission and may be unavailable or imprecise; the picker
displays the reported GPS accuracy and does not label coordinates as exact.

The dispatcher live incident map, admin's **Live Incident Map** tab, and agency
workspace use the interactive map as well. Panning the map does not change a
reported incident's coordinates; selecting an incident marker focuses that
incident. Authorized agency accounts see only incidents assigned to their
Firebase `agency` custom claim.

Mapbox usage is subject to the project's account pricing and access-token
configuration. The public token must be authorized for the Maps SDK and Search
Box APIs, and restricted to the required applications. Native Android/iOS
location permission declarations and platform configuration must be completed
before shipping the citizen mobile app.

Firebase Auth sessions use local browser persistence. Firestore is the live
incident backend: authenticated citizens see their own reports, dispatchers and
admins coordinate incidents, and agencies see assignments matching their
trusted `agency` custom claim. The response lifecycle is **Dispatched →
Acknowledged → InProgress → Resolved**. Agency actions append status-history
entries, and Firestore snapshots update dispatcher and citizen views in real
time. The dispatcher remains responsible for verifying reports and assigning
agencies. Firestore web persistence is enabled, but a report is not confirmed
until the backend acknowledges its write.
Offline queued reports that appear from local cache are marked as not confirmed
in the citizen activity list until Firestore acknowledges them.

Citizens can open **Report updates** from the home-screen bell to review the
status history for their own reports. When SUGID is open and the citizen has
granted browser notification permission, new server-confirmed status changes
also appear as browser notifications. This does not provide background or
offline push delivery. Push delivery requires a trusted server-side sender
(such as Cloud Functions) and Web Push VAPID setup. Do not put service-account
credentials in the client.

The legacy SMS path remains a demo flow. In Flutter debug builds, the citizen
portal also provides **Try citizen demo — no SMS**. This uses a local sample
identity; reports and response updates remain in the current demo session and
are not sent to responders. A demo report is labeled as local in the app. This
option is not available in release builds.

Staff demo accounts are available only in Flutter debug builds:

| Role | Email | Password |
| --- | --- | --- |
| Dispatcher | `dispatcher@iloilocity.gov.ph` | `CdrrmoEoc#2026` |
| Administrator | `admin@sugid.local` | `AdminDemo2026!` |
| ICER agency | `agency@sugid.local` | `AgencyDemo2026!` |

Open the staff portal, select a role, and use **Fill Demo** to populate its
credentials. The agency account opens a local demo workspace where response
actions are not shared with other users. These demo identities do not
authenticate with Firebase, and staff demo sign-in is disabled in release
builds. Do not deploy a debug build or use these credentials for real
operations.

Citizen account sign-in with phone and password does not send an SMS.
Registration and password reset verify the phone number. For development
without real SMS, configure a fictional Firebase Authentication test number
and code in the Firebase console.

Seed incidents and demo changes stay local and are not synced to Firestore.
Firestore user profiles may be created by their authenticated owner with the
`citizen` role only; role changes are denied to clients. Production
dispatcher/admin/agency access requires Firebase Authentication and trusted
custom claims provisioned and verified outside the client. Do not use real
personal or emergency data until Firebase setup, rules, and the end-to-end
data workflow have been tested. Deploy the updated `firestore.rules` to the
intended Firebase project before testing the production workflow. Agency claim
values must exactly match the `assignedAgency` strings written by dispatchers.
