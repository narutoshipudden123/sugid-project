import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';

import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/screens/auth/citizen_account_screen.dart';
import 'package:sugid/screens/auth/citizen_entry_screen.dart';
import 'package:sugid/screens/citizen/profile_screen.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/firebase_citizen_auth_service.dart';
import 'package:sugid/services/firebase_staff_auth_service.dart';
import 'package:sugid/services/incident_service.dart';

import 'citizen_login_stage_b_test.mocks.dart';

@GenerateMocks(
  [
    FirebaseAuth,
    FirebaseFirestore,
    User,
    UserCredential,
    IdTokenResult,
  ],
  customMocks: [
    MockSpec<CollectionReference<Map<String, dynamic>>>(
      as: #MockUsersCollectionRef,
    ),
    MockSpec<DocumentReference<Map<String, dynamic>>>(
      as: #MockUserDocRef,
    ),
    MockSpec<DocumentSnapshot<Map<String, dynamic>>>(
      as: #MockUserDocSnap,
    ),
  ],
)
void main() {
  late MockFirebaseAuth mockAuth;
  late MockFirebaseFirestore mockFirestore;
  late MockUsersCollectionRef mockUsersCollection;
  late MockUserDocRef mockUserDocRef;
  late MockUserDocSnap mockUserDocSnap;
  late MockUser mockUser;
  late MockUserCredential mockUserCredential;
  late MockIdTokenResult mockTokenResult;
  late FirebaseCitizenAuthService citizenAuthService;

  setUp(() {
    mockAuth = MockFirebaseAuth();
    mockFirestore = MockFirebaseFirestore();
    mockUsersCollection = MockUsersCollectionRef();
    mockUserDocRef = MockUserDocRef();
    mockUserDocSnap = MockUserDocSnap();
    mockUser = MockUser();
    mockUserCredential = MockUserCredential();
    mockTokenResult = MockIdTokenResult();

    when(mockFirestore.collection('users')).thenReturn(mockUsersCollection);
    when(mockUsersCollection.doc(any)).thenReturn(mockUserDocRef);
    when(mockUserDocRef.get()).thenAnswer((_) async => mockUserDocSnap);
    when(mockAuth.currentUser).thenReturn(null);
    when(mockAuth.signOut()).thenAnswer((_) async {});
    when(mockUser.getIdTokenResult(any)).thenAnswer((_) async => mockTokenResult);
    when(mockTokenResult.claims).thenReturn(<String, dynamic>{});
    when(mockUserCredential.user).thenReturn(mockUser);

    citizenAuthService = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
    );
  });

  void stubActiveCitizenUser({
    required String uid,
    required String authEmail,
    required String? authPhone,
    required Map<String, dynamic>? profileData,
    bool profileExists = true,
    Map<String, dynamic> claims = const <String, dynamic>{},
  }) {
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.email).thenReturn(authEmail);
    when(mockUser.phoneNumber).thenReturn(authPhone);
    when(mockUser.displayName).thenReturn('Juan Dela Cruz');
    when(mockTokenResult.claims).thenReturn(claims);
    when(mockUserDocSnap.exists).thenReturn(profileExists);
    when(mockUserDocSnap.data()).thenReturn(profileData);
  }

  Map<String, dynamic> citizenProfile({
    required String uid,
    required String phoneNumber,
    bool isActive = true,
    String role = 'citizen',
    String? email,
  }) {
    return <String, dynamic>{
      'uid': uid,
      'phoneNumber': phoneNumber,
      'fullName': 'Juan Dela Cruz',
      'barangay': 'Jaro - Democracia',
      'role': role,
      'isActive': isActive,
      'email': ?email,
      'createdAt': Timestamp.fromDate(DateTime(2026, 10, 21)),
    };
  }

  test('new @auth.sugid.ph citizen login preserves UID and hides synthetic email', () async {
    const uid = 'citizen-new-001';
    const normalizedPhone = '+639171234567';
    const syntheticEmail = '639171234567@auth.sugid.ph';

    stubActiveCitizenUser(
      uid: uid,
      authEmail: syntheticEmail,
      authPhone: normalizedPhone,
      profileData: citizenProfile(uid: uid, phoneNumber: normalizedPhone),
    );
    when(
      mockAuth.signInWithEmailAndPassword(
        email: syntheticEmail,
        password: 'Password123!',
      ),
    ).thenAnswer((_) async => mockUserCredential);

    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: citizenAuthService,
    );

    final ok = await authProvider.loginCitizenWithPhonePassword(
      phoneNumber: '0917 123 4567',
      password: 'Password123!',
    );

    expect(ok, isTrue);
    expect(authProvider.currentUser?.uid, uid);
    expect(authProvider.currentUser?.phoneNumber, normalizedPhone);
    expect(authProvider.currentUser?.email, isEmpty);
    verify(
      mockAuth.signInWithEmailAndPassword(
        email: syntheticEmail,
        password: 'Password123!',
      ),
    ).called(1);
    verifyNever(
      mockAuth.signInWithEmailAndPassword(
        email: 'citizen.639171234567@login.sugid.invalid',
        password: 'Password123!',
      ),
    );
    verifyNever(
      mockAuth.createUserWithEmailAndPassword(
        email: anyNamed('email'),
        password: anyNamed('password'),
      ),
    );
  });

  test('legacy @login.sugid.invalid fallback succeeds on user-not-found and invalid-credential while preserving UID', () async {
    const uid = 'legacy-uid-123';
    const normalizedPhone = '+639912341234';
    const primaryEmail = '639912341234@auth.sugid.ph';
    const legacyEmail = 'citizen.639912341234@login.sugid.invalid';

    for (final errorCode in ['user-not-found', 'invalid-credential']) {
      reset(mockAuth);
      when(mockAuth.currentUser).thenReturn(null);
    when(mockAuth.signOut()).thenAnswer((_) async {});
      stubActiveCitizenUser(
        uid: uid,
        authEmail: legacyEmail,
        authPhone: normalizedPhone,
        profileData: citizenProfile(uid: uid, phoneNumber: normalizedPhone),
      );

      when(
        mockAuth.signInWithEmailAndPassword(
          email: primaryEmail,
          password: 'LegacyPass1!',
        ),
      ).thenThrow(FirebaseAuthException(code: errorCode));
      when(
        mockAuth.signInWithEmailAndPassword(
          email: legacyEmail,
          password: 'LegacyPass1!',
        ),
      ).thenAnswer((_) async => mockUserCredential);

      final user = await citizenAuthService.signInWithPhoneAndPassword(
        rawPhoneNumber: '+63 991 234 1234',
        password: 'LegacyPass1!',
      );

      expect(user.uid, uid);
      expect(user.phoneNumber, normalizedPhone);
      expect(user.email, isEmpty);
      verify(
        mockAuth.signInWithEmailAndPassword(
          email: primaryEmail,
          password: 'LegacyPass1!',
        ),
      ).called(1);
      verify(
        mockAuth.signInWithEmailAndPassword(
          email: legacyEmail,
          password: 'LegacyPass1!',
        ),
      ).called(1);
    }
  });

  test('incorrect password returns generic error and never exposes synthetic emails', () async {
    const primaryEmail = '639171234567@auth.sugid.ph';
    const legacyEmail = 'citizen.639171234567@login.sugid.invalid';

    when(
      mockAuth.signInWithEmailAndPassword(
        email: primaryEmail,
        password: 'WrongPassword!',
      ),
    ).thenThrow(FirebaseAuthException(code: 'wrong-password'));

    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: citizenAuthService,
    );

    final okWrong = await authProvider.loginCitizenWithPhonePassword(
      phoneNumber: '09171234567',
      password: 'WrongPassword!',
    );

    expect(okWrong, isFalse);
    expect(authProvider.currentUser, isNull);
    expect(authProvider.errorMessage, isNot(contains('@auth.sugid.ph')));
    expect(authProvider.errorMessage, isNot(contains('@login.sugid.invalid')));
    expect(
      authProvider.errorMessage,
      'Incorrect sign-in credentials. Check your details and try again.',
    );
    verifyNever(
      mockAuth.signInWithEmailAndPassword(
        email: legacyEmail,
        password: anyNamed('password'),
      ),
    );

    reset(mockAuth);
    when(mockAuth.currentUser).thenReturn(null);
    when(
      mockAuth.signInWithEmailAndPassword(
        email: anyNamed('email'),
        password: anyNamed('password'),
      ),
    ).thenThrow(
      FirebaseAuthException(
        code: 'invalid-credential',
        message: 'Invalid credential for 639171234567@auth.sugid.ph',
      ),
    );

    final okInvalid = await authProvider.loginCitizenWithPhonePassword(
      phoneNumber: '09171234567',
      password: 'WrongPassword!',
    );

    expect(okInvalid, isFalse);
    expect(authProvider.errorMessage, isNot(contains('@auth.sugid.ph')));
    expect(authProvider.errorMessage, isNot(contains('@login.sugid.invalid')));
    expect(
      authProvider.errorMessage,
      'Incorrect sign-in credentials. Check your details and try again.',
    );
  });

  test('invalid phone number is rejected before hitting FirebaseAuth or Firestore', () async {
    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: citizenAuthService,
    );
    await Future<void>.delayed(Duration.zero);
    clearInteractions(mockAuth);

    final ok = await authProvider.loginCitizenWithPhonePassword(
      phoneNumber: '0817123',
      password: 'Password123!',
    );

    expect(ok, isFalse);
    expect(authProvider.currentUser, isNull);
    expect(authProvider.errorMessage, contains('valid Philippine mobile number'));
    verifyZeroInteractions(mockAuth);
    verifyZeroInteractions(mockFirestore);
  });

  test('missing Firestore profile signs out and rejects citizen login', () async {
    const uid = 'citizen-no-profile';
    const syntheticEmail = '639171234567@auth.sugid.ph';

    stubActiveCitizenUser(
      uid: uid,
      authEmail: syntheticEmail,
      authPhone: '+639171234567',
      profileExists: false,
      profileData: null,
    );
    when(
      mockAuth.signInWithEmailAndPassword(
        email: syntheticEmail,
        password: 'Password123!',
      ),
    ).thenAnswer((_) async => mockUserCredential);

    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: citizenAuthService,
    );

    final ok = await authProvider.loginCitizenWithPhonePassword(
      phoneNumber: '09171234567',
      password: 'Password123!',
    );

    expect(ok, isFalse);
    expect(authProvider.currentUser, isNull);
    verify(mockAuth.signOut()).called(1);
  });

  test('inactive citizen profile signs out and rejects citizen login', () async {
    const uid = 'citizen-inactive';
    const normalizedPhone = '+639171234567';
    const syntheticEmail = '639171234567@auth.sugid.ph';

    stubActiveCitizenUser(
      uid: uid,
      authEmail: syntheticEmail,
      authPhone: normalizedPhone,
      profileData: citizenProfile(
        uid: uid,
        phoneNumber: normalizedPhone,
        isActive: false,
      ),
    );
    when(
      mockAuth.signInWithEmailAndPassword(
        email: syntheticEmail,
        password: 'Password123!',
      ),
    ).thenAnswer((_) async => mockUserCredential);

    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: citizenAuthService,
    );

    final ok = await authProvider.loginCitizenWithPhonePassword(
      phoneNumber: '09171234567',
      password: 'Password123!',
    );

    expect(ok, isFalse);
    expect(authProvider.currentUser, isNull);
    verify(mockAuth.signOut()).called(1);
  });

  test('phone mismatch between submitted phone and Firestore profile signs out and rejects', () async {
    const uid = 'citizen-mismatch';
    const syntheticEmail = '639171234567@auth.sugid.ph';

    stubActiveCitizenUser(
      uid: uid,
      authEmail: syntheticEmail,
      authPhone: '+639171234567',
      profileData: citizenProfile(
        uid: uid,
        phoneNumber: '+639998887777',
      ),
    );
    when(
      mockAuth.signInWithEmailAndPassword(
        email: syntheticEmail,
        password: 'Password123!',
      ),
    ).thenAnswer((_) async => mockUserCredential);

    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: citizenAuthService,
    );

    final ok = await authProvider.loginCitizenWithPhonePassword(
      phoneNumber: '09171234567',
      password: 'Password123!',
    );

    expect(ok, isFalse);
    expect(authProvider.currentUser, isNull);
    verify(mockAuth.signOut()).called(1);
  });

  test('missing verified Firebase phone number signs out and rejects citizen login', () async {
    const uid = 'legacy-no-phone';
    const legacyEmail = 'citizen.639912341234@login.sugid.invalid';

    stubActiveCitizenUser(
      uid: uid,
      authEmail: legacyEmail,
      authPhone: null,
      profileData: citizenProfile(uid: uid, phoneNumber: '+639912341234'),
    );
    when(
      mockAuth.signInWithEmailAndPassword(
        email: '639912341234@auth.sugid.ph',
        password: 'Password123!',
      ),
    ).thenThrow(FirebaseAuthException(code: 'user-not-found'));
    when(
      mockAuth.signInWithEmailAndPassword(
        email: legacyEmail,
        password: 'Password123!',
      ),
    ).thenAnswer((_) async => mockUserCredential);

    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: citizenAuthService,
    );

    final ok = await authProvider.loginCitizenWithPhonePassword(
      phoneNumber: '09912341234',
      password: 'Password123!',
    );

    expect(ok, isFalse);
    expect(authProvider.currentUser, isNull);
    verify(mockAuth.signOut()).called(1);
  });

  test('staff account with dispatcher/admin/agency claim is rejected from citizen login and signed out', () async {
    const syntheticEmail = '639171234567@auth.sugid.ph';

    for (final staffRole in ['dispatcher', 'admin', 'agency']) {
      reset(mockAuth);
      when(mockAuth.currentUser).thenReturn(null);
    when(mockAuth.signOut()).thenAnswer((_) async {});
      stubActiveCitizenUser(
        uid: 'staff-$staffRole',
        authEmail: syntheticEmail,
        authPhone: '+639171234567',
        claims: <String, dynamic>{'role': staffRole, 'isActive': true},
        profileData: citizenProfile(
          uid: 'staff-$staffRole',
          phoneNumber: '+639171234567',
        ),
      );
      when(
        mockAuth.signInWithEmailAndPassword(
          email: syntheticEmail,
          password: 'Password123!',
        ),
      ).thenAnswer((_) async => mockUserCredential);

      final authProvider = AuthProvider(
        AuthService(useDemoSession: false),
        firebaseCitizenAuthService: citizenAuthService,
      );

      final ok = await authProvider.loginCitizenWithPhonePassword(
        phoneNumber: '09171234567',
        password: 'Password123!',
      );

      expect(ok, isFalse);
      expect(authProvider.currentUser, isNull);
      verify(mockAuth.signOut()).called(1);
      verifyNever(mockUserDocRef.get());
    }
  });

  test('network-request-failed and too-many-requests skip legacy fallback and surface safe error', () async {
    const primaryEmail = '639171234567@auth.sugid.ph';
    const legacyEmail = 'citizen.639171234567@login.sugid.invalid';

    for (final code in ['network-request-failed', 'too-many-requests']) {
      reset(mockAuth);
      when(mockAuth.currentUser).thenReturn(null);
      when(
        mockAuth.signInWithEmailAndPassword(
          email: primaryEmail,
          password: 'Password123!',
        ),
      ).thenThrow(FirebaseAuthException(code: code));

      final authProvider = AuthProvider(
        AuthService(useDemoSession: false),
        firebaseCitizenAuthService: citizenAuthService,
      );

      final ok = await authProvider.loginCitizenWithPhonePassword(
        phoneNumber: '09171234567',
        password: 'Password123!',
      );

      expect(ok, isFalse);
      expect(authProvider.currentUser, isNull);
      expect(authProvider.errorMessage, isNotNull);
      expect(authProvider.errorMessage, isNot(contains('@auth.sugid.ph')));
      verifyNever(
        mockAuth.signInWithEmailAndPassword(
          email: legacyEmail,
          password: anyNamed('password'),
        ),
      );
    }
  });

  test('restoreSession restores both @auth.sugid.ph and @login.sugid.invalid sessions without exposing synthetic email', () async {
    for (final entry in [
      (
        uid: 'uid-new',
        email: '639171234567@auth.sugid.ph',
        phone: '+639171234567',
      ),
      (
        uid: 'uid-legacy',
        email: 'citizen.639912341234@login.sugid.invalid',
        phone: '+639912341234',
      ),
    ]) {
      reset(mockAuth);
      when(mockAuth.currentUser).thenReturn(null);
    when(mockAuth.signOut()).thenAnswer((_) async {});
      when(mockAuth.currentUser).thenReturn(mockUser);
      stubActiveCitizenUser(
        uid: entry.uid,
        authEmail: entry.email,
        authPhone: entry.phone,
        profileData: citizenProfile(
          uid: entry.uid,
          phoneNumber: entry.phone,
          email: entry.email,
        ),
      );

      final restored = await citizenAuthService.restoreSession();

      expect(restored, isNotNull);
      expect(restored!.uid, entry.uid);
      expect(restored.phoneNumber, entry.phone);
      expect(restored.email, isEmpty);
      verifyNever(mockAuth.signOut());
    }
  });

  test('restoreSession rejects inactive/mismatched citizen via signOut but ignores staff claims without signOut', () async {
    when(mockAuth.currentUser).thenReturn(mockUser);
    stubActiveCitizenUser(
      uid: 'staff-001',
      authEmail: 'staff@agency.gov.ph',
      authPhone: null,
      claims: <String, dynamic>{'role': 'dispatcher', 'isActive': true},
      profileData: null,
    );
    expect(await citizenAuthService.restoreSession(), isNull);
    verifyNever(mockAuth.signOut());

    reset(mockAuth);
    when(mockAuth.currentUser).thenReturn(null);
    when(mockAuth.signOut()).thenAnswer((_) async {});
    when(mockAuth.currentUser).thenReturn(mockUser);
    stubActiveCitizenUser(
      uid: 'citizen-inactive',
      authEmail: '639171234567@auth.sugid.ph',
      authPhone: '+639171234567',
      profileData: citizenProfile(
        uid: 'citizen-inactive',
        phoneNumber: '+639171234567',
        isActive: false,
      ),
    );
    expect(await citizenAuthService.restoreSession(), isNull);
    verify(mockAuth.signOut()).called(1);
  });

  testWidgets('CitizenEntryScreen and CitizenAccountScreen login modes show mobile number + password with no email field', (tester) async {
    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: citizenAuthService,
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: authProvider,
        child: const MaterialApp(home: CitizenEntryScreen()),
      ),
    );

    expect(find.text('Philippine mobile number'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Email'), findsNothing);
    expect(find.textContaining('@auth.sugid.ph'), findsNothing);
    expect(find.textContaining('@login.sugid.invalid'), findsNothing);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: authProvider,
        child: const MaterialApp(home: CitizenAccountScreen()),
      ),
    );

    expect(find.text('Philippine mobile number'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Email'), findsNothing);
  });

  testWidgets('ProfileScreen hides empty email while preserving phone number display', (tester) async {
    final authService = AuthService(useDemoSession: false);
    authService.setCurrentUser(
      UserModel(
        uid: 'citizen-001',
        email: '',
        fullName: 'Juan Dela Cruz',
        phoneNumber: '+639171234567',
        role: 'citizen',
        barangay: 'Jaro - Democracia',
        isActive: true,
        createdAt: DateTime(2026, 10, 21),
      ),
    );
    final authProvider = AuthProvider(authService);
    final incidentProvider = IncidentProvider(IncidentService());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<IncidentProvider>.value(value: incidentProvider),
        ],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('+639171234567'), findsNWidgets(2));
    final phoneField = tester.widget<TextFormField>(
      find.byKey(const Key('profile-verified-phone-field')),
    );
    expect(phoneField.enabled, isFalse);
    expect(phoneField.controller?.text, '+639171234567');
    expect(find.textContaining('•'), findsNothing);
    expect(find.textContaining('null'), findsNothing);
  });

  group('AUTH-03 Service Forced Refresh & UID-Aware Cleanup', () {
    test('citizen restoreSession forces ID token refresh and propagates user-disabled instead of restoring cached token', () async {
      when(mockAuth.currentUser).thenReturn(mockUser);
      stubActiveCitizenUser(
        uid: 'citizen-disabled-01',
        authEmail: '639171234567@auth.sugid.ph',
        authPhone: '+639171234567',
        profileData: citizenProfile(
          uid: 'citizen-disabled-01',
          phoneNumber: '+639171234567',
        ),
      );
      when(
        mockUser.getIdTokenResult(true),
      ).thenThrow(FirebaseAuthException(code: 'user-disabled'));

      await expectLater(
        citizenAuthService.restoreSession(),
        throwsA(
          isA<FirebaseAuthException>().having(
            (e) => e.code,
            'code',
            'user-disabled',
          ),
        ),
      );
      verify(mockUser.getIdTokenResult(true)).called(1);
      verifyNever(mockUserDocRef.get());
    });

    test('citizen and staff UID-aware signOut never signs out a newer Firebase UID', () async {
      final newerUser = MockUser();
      when(newerUser.uid).thenReturn('uid-newer');
      when(mockAuth.currentUser).thenReturn(newerUser);

      await citizenAuthService.signOut(expectedUid: 'uid-stale');
      verifyNever(mockAuth.signOut());

      final staffService = FirebaseStaffAuthService(mockAuth);
      await staffService.signOut(expectedUid: 'uid-stale');
      verifyNever(mockAuth.signOut());

      await staffService.signOut(expectedUid: 'uid-newer');
      verify(mockAuth.signOut()).called(1);
    });

    test('citizen post-auth signIn failure does not sign out if Firebase currentUser switched to a newer UID', () async {
      const staleUid = 'citizen-stale-post-auth';
      const syntheticEmail = '639171234567@auth.sugid.ph';
      final newerUser = MockUser();
      when(newerUser.uid).thenReturn('uid-newer-session');

      stubActiveCitizenUser(
        uid: staleUid,
        authEmail: syntheticEmail,
        authPhone: '+639171234567',
        profileExists: false,
        profileData: null,
      );
      when(
        mockAuth.signInWithEmailAndPassword(
          email: syntheticEmail,
          password: 'Password123!',
        ),
      ).thenAnswer((_) async {
        when(mockAuth.currentUser).thenReturn(newerUser);
        return mockUserCredential;
      });

      await expectLater(
        citizenAuthService.signInWithPhoneAndPassword(
          rawPhoneNumber: '09171234567',
          password: 'Password123!',
        ),
        throwsA(isA<FirebaseAuthException>()),
      );
      verifyNever(mockAuth.signOut());
    });
  });

  group('UI-01C Citizen Profile Hydration & Service Updates', () {
    test(
      'signInWithPhoneAndPassword hydrates emergencyContactName and emergencyContactPhone',
      () async {
        const uid = 'citizen-hydrate-login';
        const phone = '+639171234567';
        const syntheticEmail = '639171234567@auth.sugid.ph';

        stubActiveCitizenUser(
          uid: uid,
          authEmail: syntheticEmail,
          authPhone: phone,
          profileData: <String, dynamic>{
            ...citizenProfile(uid: uid, phoneNumber: phone),
            'emergencyContactName': '  Maria Dela Cruz  ',
            'emergencyContactPhone': '  (033) 337-3011  ',
          },
        );
        when(
          mockAuth.signInWithEmailAndPassword(
            email: syntheticEmail,
            password: 'Password123!',
          ),
        ).thenAnswer((_) async => mockUserCredential);

        final user = await citizenAuthService.signInWithPhoneAndPassword(
          rawPhoneNumber: '0917 123 4567',
          password: 'Password123!',
        );

        expect(user.emergencyContactName, 'Maria Dela Cruz');
        expect(user.emergencyContactPhone, '(033) 337-3011');
      },
    );

    test(
      'restoreSession hydrates emergency contact fields and safely handles missing or null values',
      () async {
        const uid = 'citizen-hydrate-restore';
        const phone = '+639171234567';
        const syntheticEmail = '639171234567@auth.sugid.ph';

        when(mockAuth.currentUser).thenReturn(mockUser);
        stubActiveCitizenUser(
          uid: uid,
          authEmail: syntheticEmail,
          authPhone: phone,
          profileData: <String, dynamic>{
            ...citizenProfile(uid: uid, phoneNumber: phone),
            'emergencyContactName': 'Elena Santos',
            'emergencyContactPhone': '+639181112222',
          },
        );

        final hydrated = await citizenAuthService.restoreSession();
        expect(hydrated, isNotNull);
        expect(hydrated!.emergencyContactName, 'Elena Santos');
        expect(hydrated.emergencyContactPhone, '+639181112222');

        when(mockUserDocSnap.data()).thenReturn(<String, dynamic>{
          ...citizenProfile(uid: uid, phoneNumber: phone),
          'emergencyContactName': null,
          'emergencyContactPhone': null,
        });
        final withNulls = await citizenAuthService.restoreSession();
        expect(withNulls, isNotNull);
        expect(withNulls!.emergencyContactName, isNull);
        expect(withNulls.emergencyContactPhone, isNull);

        when(mockUserDocSnap.data()).thenReturn(
          citizenProfile(uid: uid, phoneNumber: phone),
        );
        final withMissing = await citizenAuthService.restoreSession();
        expect(withMissing, isNotNull);
        expect(withMissing!.emergencyContactName, isNull);
        expect(withMissing.emergencyContactPhone, isNull);
      },
    );

    test(
      'updateCitizenProfile writes only the four allowed fields, trims values, normalizes PH mobile, and syncs displayName',
      () async {
        const uid = 'citizen-update-01';
        const verifiedPhone = '+639171234567';
        final currentUser = UserModel(
          uid: uid,
          email: '',
          fullName: 'Juan Dela Cruz',
          phoneNumber: verifiedPhone,
          role: 'citizen',
          barangay: 'Jaro - Plaza Rizal',
          isActive: true,
          createdAt: DateTime(2026, 10, 21),
        );

        when(mockAuth.currentUser).thenReturn(mockUser);
        when(mockUser.uid).thenReturn(uid);
        when(mockUser.displayName).thenReturn('Juan Dela Cruz');
        when(mockUserDocRef.update(any)).thenAnswer((_) async {});
        when(mockUser.updateDisplayName(any)).thenAnswer((_) async {});

        final updated = await citizenAuthService.updateCitizenProfile(
          currentUser: currentUser,
          fullName: '  Juan M. Dela Cruz  ',
          barangay: '  Mandurriao - Diversion Road  ',
          emergencyContactName: '  Maria Dela Cruz  ',
          emergencyContactPhone: '  0918 555 0199  ',
        );

        final captured =
            verify(mockUserDocRef.update(captureAny)).captured.single
                as Map<Object?, Object?>;
        expect(captured.keys.toSet(), <String>{
          'fullName',
          'barangay',
          'emergencyContactName',
          'emergencyContactPhone',
        });
        expect(captured['fullName'], 'Juan M. Dela Cruz');
        expect(captured['barangay'], 'Mandurriao - Diversion Road');
        expect(captured['emergencyContactName'], 'Maria Dela Cruz');
        expect(captured['emergencyContactPhone'], '+639185550199');
        expect(captured.containsKey('phoneNumber'), isFalse);
        expect(captured.containsKey('role'), isFalse);
        expect(captured.containsKey('uid'), isFalse);
        expect(captured.containsKey('isActive'), isFalse);

        verify(mockUser.updateDisplayName('Juan M. Dela Cruz')).called(1);
        expect(updated.fullName, 'Juan M. Dela Cruz');
        expect(updated.barangay, 'Mandurriao - Diversion Road');
        expect(updated.phoneNumber, verifiedPhone);
        expect(updated.emergencyContactName, 'Maria Dela Cruz');
        expect(updated.emergencyContactPhone, '+639185550199');
      },
    );

    test(
      'updateCitizenProfile accepts standard Philippine/Iloilo landlines and normalizes blank optional fields to null',
      () async {
        const uid = 'citizen-update-02';
        final currentUser = UserModel(
          uid: uid,
          email: '',
          fullName: 'Juan Dela Cruz',
          phoneNumber: '+639171234567',
          role: 'citizen',
          barangay: 'Jaro - Plaza Rizal',
          emergencyContactName: 'Old Contact',
          emergencyContactPhone: '+639181112222',
          isActive: true,
          createdAt: DateTime(2026, 10, 21),
        );

        when(mockAuth.currentUser).thenReturn(mockUser);
        when(mockUser.uid).thenReturn(uid);
        when(mockUser.displayName).thenReturn('Juan Dela Cruz');
        when(mockUserDocRef.update(any)).thenAnswer((_) async {});

        final landlineUpdated = await citizenAuthService.updateCitizenProfile(
          currentUser: currentUser,
          fullName: 'Juan Dela Cruz',
          barangay: 'City Proper - Calle Real',
          emergencyContactName: 'Iloilo Home',
          emergencyContactPhone: '  (033)   337-3011  ',
        );
        expect(landlineUpdated.emergencyContactPhone, '(033) 337-3011');

        final cleared = await citizenAuthService.updateCitizenProfile(
          currentUser: landlineUpdated,
          fullName: 'Juan Dela Cruz',
          barangay: 'City Proper - Calle Real',
          emergencyContactName: '   ',
          emergencyContactPhone: '   ',
        );
        expect(cleared.emergencyContactName, isNull);
        expect(cleared.emergencyContactPhone, isNull);

        final capturedUpdates = verify(mockUserDocRef.update(captureAny)).captured;
        final clearPayload = capturedUpdates.last as Map<Object?, Object?>;
        expect(clearPayload['emergencyContactName'], isNull);
        expect(clearPayload['emergencyContactPhone'], isNull);
      },
    );

    test(
      'updateCitizenProfile validates required fields and phone formats and propagates Firestore failures',
      () async {
        const uid = 'citizen-update-03';
        final currentUser = UserModel(
          uid: uid,
          email: '',
          fullName: 'Juan Dela Cruz',
          phoneNumber: '+639171234567',
          role: 'citizen',
          barangay: 'Jaro - Plaza Rizal',
          isActive: true,
          createdAt: DateTime(2026, 10, 21),
        );

        when(mockAuth.currentUser).thenReturn(mockUser);
        when(mockUser.uid).thenReturn(uid);
        when(mockUser.displayName).thenReturn('Juan Dela Cruz');

        await expectLater(
          citizenAuthService.updateCitizenProfile(
            currentUser: currentUser,
            fullName: '   ',
            barangay: 'Jaro - Plaza Rizal',
          ),
          throwsA(isA<FormatException>()),
        );
        await expectLater(
          citizenAuthService.updateCitizenProfile(
            currentUser: currentUser,
            fullName: 'Juan Dela Cruz',
            barangay: '   ',
          ),
          throwsA(isA<FormatException>()),
        );

        for (final badPhone in <String>[
          'abc-1234',
          '12345',
          '0917123',
          '(033 337-3011',
          '0917123456789012345',
          List.filled(41, '9').join(),
        ]) {
          await expectLater(
            citizenAuthService.updateCitizenProfile(
              currentUser: currentUser,
              fullName: 'Juan Dela Cruz',
              barangay: 'Jaro - Plaza Rizal',
              emergencyContactPhone: badPhone,
            ),
            throwsA(isA<FormatException>()),
            reason: 'Expected invalid emergency contact phone "$badPhone" to fail',
          );
        }
        verifyNever(mockUserDocRef.update(any));

        when(mockUserDocRef.update(any)).thenThrow(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message: 'Missing or insufficient permissions.',
          ),
        );
        await expectLater(
          citizenAuthService.updateCitizenProfile(
            currentUser: currentUser,
            fullName: 'Juan Dela Cruz',
            barangay: 'Jaro - Plaza Rizal',
          ),
          throwsA(isA<FirebaseException>()),
        );
      },
    );

    test(
      'updateCitizenProfile succeeds when Firestore write succeeds even if Auth displayName sync fails',
      () async {
        const uid = 'citizen-update-04';
        final currentUser = UserModel(
          uid: uid,
          email: '',
          fullName: 'Old Name',
          phoneNumber: '+639171234567',
          role: 'citizen',
          barangay: 'Jaro - Plaza Rizal',
          isActive: true,
          createdAt: DateTime(2026, 10, 21),
        );

        when(mockAuth.currentUser).thenReturn(mockUser);
        when(mockUser.uid).thenReturn(uid);
        when(mockUser.displayName).thenReturn('Old Name');
        when(mockUserDocRef.update(any)).thenAnswer((_) async {});
        when(mockUser.updateDisplayName('New Name')).thenThrow(
          FirebaseAuthException(code: 'network-request-failed'),
        );

        final updated = await citizenAuthService.updateCitizenProfile(
          currentUser: currentUser,
          fullName: 'New Name',
          barangay: 'Jaro - Plaza Rizal',
        );

        expect(updated.fullName, 'New Name');
        verify(mockUserDocRef.update(any)).called(1);
        verify(mockUser.updateDisplayName('New Name')).called(1);
      },
    );
  });
}
