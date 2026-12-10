# Local Firebase Emulator Development

SUGID's local emulator configuration uses the non-production Firebase project
ID `demo-sugid` and these dedicated ports:

| Emulator | Port |
| --- | ---: |
| Authentication | 9099 |
| Cloud Firestore | 8080 |
| Cloud Storage | 9199 |
| Emulator UI | 4000 |

Start the emulators from PowerShell with:

```powershell
firebase emulators:start --project demo-sugid
```

The app does not connect to emulators by default. Opt in explicitly when
launching Flutter:

```powershell
$flutter = 'C:\Users\Raf\Desktop\Sugid\flutter\bin\flutter.bat'
& $flutter run -d chrome `
  --dart-define=SUGID_USE_FIREBASE_EMULATORS=true `
  --dart-define=SUGID_FIREBASE_EMULATOR_HOST=127.0.0.1
```

For an Android emulator, use the host alias that reaches the Windows host:

```powershell
& $flutter run -d emulator-5554 `
  --dart-define=SUGID_USE_FIREBASE_EMULATORS=true `
  --dart-define=SUGID_FIREBASE_EMULATOR_HOST=10.0.2.2
```

For a physical device, replace the host value with the Windows computer's
LAN address and ensure the emulator ports are reachable on the local network.
Never pass the emulator switch to a production or release launch.

The Auth, Firestore, and Storage emulators all load the repository's existing
`firestore.rules` and `storage.rules`. No emulator-only permissive rules are
used. The Emulator UI is available at <http://127.0.0.1:4000>.
## Security rule tests

The local Node harness targets only the `demo-sugid` emulators:

```powershell
npm install
npm run test:security
```

The suites in `test/security/` use the repository's current rules and create
only synthetic emulator data. They do not deploy rules or access the
production project.

## Staff custom claims (local emulator)

Manage staff custom claims (`role`, `isActive`, canonical `agency`) against the
local Auth Emulator (`127.0.0.1:9099`, project `demo-sugid`) using the five
supported commands (`inspect`, `set`, `activate`, `deactivate`, `revoke`), with
zero service account credentials required:

```powershell
# Inspect current claims (read-only)
npm run staff:claims -- inspect --uid <uid> --emulator

# Preview (zero writes) before applying
npm run staff:claims -- set --uid <uid> --role agency --agency ICER --active true --dry-run --emulator

# Apply staff role (short aliases normalize to exact canonical agency names)
npm run staff:claims -- set --uid <uid> --role agency --agency ICER --active true --emulator
npm run staff:claims -- set --uid <uid> --role dispatcher --active true --emulator

# Deactivate, reactivate, or revoke staff claims
npm run staff:claims -- deactivate --uid <uid> --emulator
npm run staff:claims -- activate --uid <uid> --emulator
npm run staff:claims -- revoke --uid <uid> --emulator
```

**Token propagation & revocation limitations:**
- After `set` or `activate`, staff must sign out and sign back in (or reload the
  SUGID app, which calls `getIdTokenResult(true)` on startup) so their Firebase
  ID token picks up the updated custom claims.
- `deactivate`, `revoke`, and `set --active false` also revoke Firebase refresh
  tokens (`revokeRefreshTokens`), preventing new ID tokens from being minted.
  However, revoking refresh tokens does **not** immediately invalidate
  already-issued Firebase ID tokens — an existing ID token may remain valid
  until it expires (up to approximately 1 hour) or until the session refreshes.

For live Firebase projects, `--emulator` must be omitted and both
`--project <projectId>` and `--confirm-production` (with valid Admin SDK
credentials via `GOOGLE_APPLICATION_CREDENTIALS` or ADC) are required for writes.
