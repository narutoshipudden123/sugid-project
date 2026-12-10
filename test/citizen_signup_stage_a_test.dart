import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:pinput/pinput.dart';
import 'package:provider/provider.dart';

import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/screens/auth/citizen_account_screen.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/firebase_citizen_auth_service.dart';

import 'citizen_signup_stage_a_test.mocks.dart';

@GenerateMocks(
  [
    FirebaseAuth,
    FirebaseFirestore,
    User,
    UserCredential,
    ConfirmationResult,
    IdTokenResult,
    UserInfo,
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
  late MockConfirmationResult mockConfirmationResult;
  late MockIdTokenResult mockTokenResult;
  User? currentAuthUser;

  setUp(() {
    mockAuth = MockFirebaseAuth();
    mockFirestore = MockFirebaseFirestore();
    mockUsersCollection = MockUsersCollectionRef();
    mockUserDocRef = MockUserDocRef();
    mockUserDocSnap = MockUserDocSnap();
    mockUser = MockUser();
    mockUserCredential = MockUserCredential();
    mockConfirmationResult = MockConfirmationResult();
    mockTokenResult = MockIdTokenResult();
    currentAuthUser = null;

    when(mockAuth.currentUser).thenAnswer((_) => currentAuthUser);
    when(mockFirestore.collection('users')).thenReturn(mockUsersCollection);
    when(mockUsersCollection.doc(any)).thenReturn(mockUserDocRef);
    when(mockUserDocRef.get()).thenAnswer((_) async => mockUserDocSnap);
    when(mockUserDocRef.set(any)).thenAnswer((_) async {});
    when(mockUserDocRef.update(any)).thenAnswer((_) async {});
    when(mockAuth.signOut()).thenAnswer((_) async {
      currentAuthUser = null;
    });
    when(mockUser.updateDisplayName(any)).thenAnswer((_) async {});
    when(mockUser.updatePassword(any)).thenAnswer((_) async {});
    when(mockUser.getIdToken(any)).thenAnswer((_) async => 'fresh-id-token');
    when(mockUser.getIdTokenResult(any)).thenAnswer((_) async => mockTokenResult);
    when(mockTokenResult.claims).thenReturn(<String, dynamic>{});
    when(mockUser.linkWithCredential(any)).thenAnswer((_) async => mockUserCredential);
  });

  test('syntheticEmailForPhone generates deterministic @auth.sugid.ph email', () {
    expect(
      FirebaseCitizenAuthService.syntheticEmailForPhone('0917 123 4567'),
      '639171234567@auth.sugid.ph',
    );
    expect(
      FirebaseCitizenAuthService.syntheticEmailForPhone('+639171234567'),
      '639171234567@auth.sugid.ph',
    );
    expect(
      FirebaseCitizenAuthService.syntheticEmailForPhone('9171234567'),
      '639171234567@auth.sugid.ph',
    );
    expect(
      () => FirebaseCitizenAuthService.syntheticEmailForPhone('12345'),
      throwsFormatException,
    );
  });

  test('Web registration retains phone UID, links synthetic credential, refreshes token, and writes 7-field profile', () async {
    const uid = 'uid-web-001';
    const phone = '+639171234567';

    when(mockAuth.signInWithPhoneNumber(phone))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUserCredential.user).thenReturn(mockUser);
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.phoneNumber).thenReturn(phone);
    when(mockUser.providerData).thenReturn([]);
    when(mockUserDocSnap.exists).thenReturn(false);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: true,
    );

    await service.sendPhoneVerification('0917 123 4567');
    await service.verifyPhoneForSignUp(
      rawPhoneNumber: '0917 123 4567',
      verificationCode: '123456',
    );
    await service.completeCitizenSignUp(
      fullName: 'Juan Dela Cruz',
      barangay: 'City Proper - Calle Real',
      password: 'Password123!',
    );

    verifyNever(
      mockAuth.createUserWithEmailAndPassword(
        email: anyNamed('email'),
        password: anyNamed('password'),
      ),
    );

    final linkVerification = verify(mockUser.linkWithCredential(captureAny));
    linkVerification.called(1);
    final linkedCred = linkVerification.captured.single as EmailAuthCredential;
    expect(linkedCred.email, '639171234567@auth.sugid.ph');
    expect(linkedCred.password, 'Password123!');

    verify(mockUser.getIdToken(true)).called(1);

    final setVerification = verify(mockUserDocRef.set(captureAny));
    setVerification.called(1);
    final written = setVerification.captured.single as Map<String, dynamic>;
    expect(written.keys.toSet(), {
      'uid',
      'phoneNumber',
      'fullName',
      'barangay',
      'role',
      'isActive',
      'createdAt',
    });
    expect(written['uid'], uid);
    expect(written['phoneNumber'], phone);
    expect(written['fullName'], 'Juan Dela Cruz');
    expect(written['barangay'], 'City Proper - Calle Real');
    expect(written['role'], 'citizen');
    expect(written['isActive'], true);
    expect(written.containsKey('email'), isFalse);

    verify(mockAuth.signOut()).called(1);
  });

  test('Android registration uses verifyPhoneNumber, PhoneAuthCredential, same UID, and writes 7-field profile', () async {
    const uid = 'uid-android-001';
    const phone = '+639181112222';

    when(
      mockAuth.verifyPhoneNumber(
        phoneNumber: phone,
        timeout: anyNamed('timeout'),
        forceResendingToken: anyNamed('forceResendingToken'),
        verificationCompleted: anyNamed('verificationCompleted'),
        verificationFailed: anyNamed('verificationFailed'),
        codeSent: anyNamed('codeSent'),
        codeAutoRetrievalTimeout: anyNamed('codeAutoRetrievalTimeout'),
      ),
    ).thenAnswer((invocation) async {
      final codeSent =
          invocation.namedArguments[#codeSent] as PhoneCodeSent;
      codeSent('ver-id-123', 42);
    });

    when(mockAuth.signInWithCredential(any)).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUserCredential.user).thenReturn(mockUser);
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.phoneNumber).thenReturn(phone);
    when(mockUser.providerData).thenReturn([]);
    when(mockUserDocSnap.exists).thenReturn(false);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: false,
    );

    await service.sendPhoneVerification('+639181112222');
    await service.verifyPhoneForSignUp(
      rawPhoneNumber: '0918 111 2222',
      verificationCode: '654321',
    );
    await service.completeCitizenSignUp(
      fullName: 'Maria Santos',
      barangay: 'Jaro - Plaza Rizal',
      password: 'Password123!',
    );

    final signInCred =
        verify(mockAuth.signInWithCredential(captureAny)).captured.single
            as PhoneAuthCredential;
    expect(signInCred.verificationId, 'ver-id-123');
    expect(signInCred.smsCode, '654321');

    final linkedCred =
        verify(mockUser.linkWithCredential(captureAny)).captured.single
            as EmailAuthCredential;
    expect(linkedCred.email, '639181112222@auth.sugid.ph');

    final written =
        verify(mockUserDocRef.set(captureAny)).captured.single
            as Map<String, dynamic>;
    expect(written['uid'], uid);
    expect(written['phoneNumber'], phone);
  });

  test('Android instant verification retains phone credential and completes registration', () async {
    const uid = 'uid-android-auto';
    const phone = '+639191112222';
    final autoCred = PhoneAuthProvider.credential(
      verificationId: 'auto-ver-id',
      smsCode: '000000',
    );

    when(
      mockAuth.verifyPhoneNumber(
        phoneNumber: phone,
        timeout: anyNamed('timeout'),
        forceResendingToken: anyNamed('forceResendingToken'),
        verificationCompleted: anyNamed('verificationCompleted'),
        verificationFailed: anyNamed('verificationFailed'),
        codeSent: anyNamed('codeSent'),
        codeAutoRetrievalTimeout: anyNamed('codeAutoRetrievalTimeout'),
      ),
    ).thenAnswer((invocation) async {
      final completed =
          invocation.namedArguments[#verificationCompleted]
              as PhoneVerificationCompleted;
      completed(autoCred);
    });

    when(mockAuth.signInWithCredential(any)).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUserCredential.user).thenReturn(mockUser);
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.phoneNumber).thenReturn(phone);
    when(mockUser.providerData).thenReturn([]);
    when(mockUserDocSnap.exists).thenReturn(false);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: false,
    );

    await service.sendPhoneVerification(phone);
    expect(service.hasInstantVerification, isTrue);

    await service.verifyPhoneForSignUp(
      rawPhoneNumber: phone,
      verificationCode: '',
    );
    await service.completeCitizenSignUp(
      fullName: 'Pedro Reyes',
      barangay: 'Molo - San Pedro',
      password: 'Password123!',
    );

    verify(mockAuth.signInWithCredential(autoCred)).called(1);
    verify(mockUserDocRef.set(any)).called(1);
  });

  test('rejects mismatched phone claim, staff accounts, existing password accounts, and duplicate credentials', () async {
    const phone = '+639171234567';
    when(mockAuth.signInWithPhoneNumber(phone))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUserCredential.user).thenReturn(mockUser);
    when(mockUser.uid).thenReturn('uid-1');

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: true,
    );

    when(mockUser.phoneNumber).thenReturn('+639999999999');
    await service.sendPhoneVerification(phone);
    await expectLater(
      service.verifyPhoneForSignUp(
        rawPhoneNumber: phone,
        verificationCode: '123456',
      ),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'phone-verification-failed',
        ),
      ),
    );
    verify(mockAuth.signOut()).called(1);

    final service2 = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: true,
    );
    when(mockUser.phoneNumber).thenReturn(phone);
    when(mockTokenResult.claims).thenReturn({'role': 'dispatcher'});
    await service2.sendPhoneVerification(phone);
    await expectLater(
      service2.verifyPhoneForSignUp(
        rawPhoneNumber: phone,
        verificationCode: '123456',
      ),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'account-already-exists',
        ),
      ),
    );

    final service3 = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: true,
    );
    final mockPasswordInfo = MockUserInfo();
    when(mockPasswordInfo.providerId).thenReturn('password');
    when(mockTokenResult.claims).thenReturn({});
    when(mockUserDocSnap.exists).thenReturn(true);
    when(mockUserDocSnap.data()).thenReturn({'role': 'citizen'});
    when(mockUser.providerData).thenReturn([mockPasswordInfo]);
    await service3.sendPhoneVerification(phone);
    await expectLater(
      service3.verifyPhoneForSignUp(
        rawPhoneNumber: phone,
        verificationCode: '123456',
      ),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'account-already-exists',
        ),
      ),
    );

    final service4 = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: true,
    );
    when(mockUserDocSnap.exists).thenReturn(false);
    when(mockUser.providerData).thenReturn([]);
    when(mockUser.linkWithCredential(any)).thenThrow(
      FirebaseAuthException(code: 'credential-already-in-use'),
    );
    await service4.sendPhoneVerification(phone);
    await service4.verifyPhoneForSignUp(
      rawPhoneNumber: phone,
      verificationCode: '123456',
    );
    await expectLater(
      service4.completeCitizenSignUp(
        fullName: 'Juan Dela Cruz',
        barangay: 'City Proper - Calle Real',
        password: 'Password123!',
      ),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'account-already-exists',
        ),
      ),
    );
    verifyNever(mockUserDocRef.set(any));
  });

  test('interrupted registration retry preserves UID and avoids duplicate linkWithCredential', () async {
    const uid = 'uid-retry-001';
    const phone = '+639171234567';

    when(mockAuth.signInWithPhoneNumber(phone))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUserCredential.user).thenReturn(mockUser);
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.phoneNumber).thenReturn(phone);
    when(mockUser.providerData).thenReturn([]);
    when(mockUserDocSnap.exists).thenReturn(false);

    var attempts = 0;
    when(mockUserDocRef.set(any)).thenAnswer((_) async {
      attempts++;
      if (attempts == 1) {
        throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      }
    });

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: true,
    );

    await service.sendPhoneVerification(phone);
    await service.verifyPhoneForSignUp(
      rawPhoneNumber: phone,
      verificationCode: '123456',
    );

    await expectLater(
      service.completeCitizenSignUp(
        fullName: 'Juan Dela Cruz',
        barangay: 'City Proper - Calle Real',
        password: 'Password123!',
      ),
      throwsA(isA<FirebaseException>()),
    );

    final mockPasswordInfo = MockUserInfo();
    when(mockPasswordInfo.providerId).thenReturn('password');
    when(mockUser.providerData).thenReturn([mockPasswordInfo]);

    await service.completeCitizenSignUp(
      fullName: 'Juan Dela Cruz',
      barangay: 'City Proper - Calle Real',
      password: 'Password123!',
    );

    verify(mockUser.linkWithCredential(any)).called(1);
    verify(mockUser.updatePassword('Password123!')).called(1);
    verify(mockUserDocRef.set(any)).called(2);
    verify(mockAuth.signOut()).called(1);
  });

  test('enforces 30s OTP cooldown between verification requests', () async {
    when(mockAuth.signInWithPhoneNumber(any))
        .thenAnswer((_) async => mockConfirmationResult);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: true,
    );

    await service.sendPhoneVerification('0917 123 4567');
    await expectLater(
      service.sendPhoneVerification('0917 123 4567'),
      throwsStateError,
    );
  });

  testWidgets('CitizenAccountScreen registration flow requires no real email field', (tester) async {
    when(mockAuth.signInWithPhoneNumber('+639171234567'))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUserCredential.user).thenReturn(mockUser);
    when(mockUser.uid).thenReturn('uid-ui-001');
    when(mockUser.phoneNumber).thenReturn('+639171234567');
    when(mockUser.providerData).thenReturn([]);
    when(mockUserDocSnap.exists).thenReturn(false);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: true,
    );
    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: service,
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: authProvider,
        child: MaterialApp(
          home: const CitizenAccountScreen(),
          routes: {
            '/citizen/login': (_) => const Scaffold(body: Text('Login route')),
          },
        ),
      ),
    );

    await tester.tap(find.text('New to SUGID? Create an account'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '0917 123 4567');
    await tester.tap(find.text('Send verification code'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(Pinput), '123456');
    await tester.tap(find.text('Verify phone number'));
    await tester.pumpAndSettle();

    expect(find.text('Complete your account'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Email'), findsNothing);
    expect(find.widgetWithText(TextField, 'Full name'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CitizenAccountScreen barangay dropdown does not overflow at narrow 360px mobile width', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    when(mockAuth.signInWithPhoneNumber('+639171234567'))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUserCredential.user).thenReturn(mockUser);
    when(mockUser.uid).thenReturn('uid-ui-mobile');
    when(mockUser.phoneNumber).thenReturn('+639171234567');
    when(mockUser.providerData).thenReturn([]);
    when(mockUserDocSnap.exists).thenReturn(false);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: mockFirestore,
      isWebOverride: true,
    );
    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: service,
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: authProvider,
        child: const MaterialApp(home: CitizenAccountScreen()),
      ),
    );

    await tester.tap(find.text('New to SUGID? Create an account'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '0917 123 4567');
    await tester.tap(find.text('Send verification code'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(Pinput), '123456');
    await tester.tap(find.text('Verify phone number'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('City Proper - General Hughes').last);
    await tester.pumpAndSettle();

    expect(find.text('City Proper - General Hughes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('AUTH-01 Temporary Firebase OTP Session Cleanup — Signup & Policy A', () {
    test(
      'refuses signup OTP before send when an existing citizen or staff Firebase session exists (even when AuthProvider is null)',
      () async {
        final existingCitizen = MockUser();
        when(existingCitizen.uid).thenReturn('existing-citizen-uid');
        when(existingCitizen.getIdTokenResult(any)).thenThrow(
          FirebaseAuthException(code: 'network-request-failed'),
        );
        currentAuthUser = existingCitizen;

        final citizenService = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: true,
        );
        final citizenAuthProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: citizenService,
        );
        await Future<void>.delayed(Duration.zero);
        expect(citizenAuthProvider.currentUser, isNull);

        final sentForCitizen = await citizenAuthProvider
            .sendCitizenPhoneVerification('0917 123 4567');
        expect(sentForCitizen, isFalse);
        expect(citizenAuthProvider.errorMessage, contains('Sign out'));
        expect(currentAuthUser, equals(existingCitizen));

        final existingStaff = MockUser();
        final staffToken = MockIdTokenResult();
        when(staffToken.claims).thenReturn(<String, dynamic>{
          'role': 'dispatcher',
          'isActive': true,
        });
        when(existingStaff.uid).thenReturn('existing-staff-uid');
        when(existingStaff.getIdTokenResult(any))
            .thenAnswer((_) async => staffToken);
        currentAuthUser = existingStaff;

        final staffService = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: true,
        );
        final staffAuthProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: staffService,
        );
        await Future<void>.delayed(Duration.zero);
        expect(staffAuthProvider.currentUser, isNull);

        final sentForStaff = await staffAuthProvider
            .sendCitizenPhoneVerification('0917 123 4567');
        expect(sentForStaff, isFalse);
        expect(staffAuthProvider.errorMessage, contains('Sign out'));
        expect(currentAuthUser, equals(existingStaff));

        verifyNever(mockAuth.signInWithPhoneNumber(any));
        verifyNever(mockAuth.signOut());
      },
    );

    test(
      'refuses signup OTP confirmation when another Firebase session appears between send and confirm without signing it out',
      () async {
        const phone = '+639171234567';
        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: true,
        );

        await service.sendPhoneVerification(phone);

        final otherSessionUser = MockUser();
        when(otherSessionUser.uid).thenReturn('foreign-session-uid');
        currentAuthUser = otherSessionUser;

        await expectLater(
          service.verifyPhoneForSignUp(
            rawPhoneNumber: phone,
            verificationCode: '123456',
          ),
          throwsStateError,
        );

        verifyNever(mockConfirmationResult.confirm(any));
        verifyNever(mockAuth.signOut());
        expect(currentAuthUser, equals(otherSessionUser));
      },
    );

    test(
      'abandoned signup after failed completion signs out temporary UID once and blocks further completion',
      () async {
        const phone = '+639171234567';
        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
          currentAuthUser = mockUser;
          return mockUserCredential;
        });
        when(mockUserCredential.user).thenReturn(mockUser);
        when(mockUser.uid).thenReturn('temp-signup-fail-exit');
        when(mockUser.phoneNumber).thenReturn(phone);
        when(mockUser.providerData).thenReturn([]);
        when(mockUserDocSnap.exists).thenReturn(false);
        when(mockUserDocRef.set(any)).thenThrow(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
        );

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: true,
        );

        await service.sendPhoneVerification(phone);
        await service.verifyPhoneForSignUp(
          rawPhoneNumber: phone,
          verificationCode: '123456',
        );
        await expectLater(
          service.completeCitizenSignUp(
            fullName: 'Juan Dela Cruz',
            barangay: 'City Proper - Calle Real',
            password: 'Password123!',
          ),
          throwsA(isA<FirebaseException>()),
        );

        await service.cancelCitizenSignUp();
        await service.cancelCitizenSignUp();

        verify(mockAuth.signOut()).called(1);
        expect(currentAuthUser, isNull);
        await expectLater(
          service.completeCitizenSignUp(
            fullName: 'Juan Dela Cruz',
            barangay: 'City Proper - Calle Real',
            password: 'Password123!',
          ),
          throwsStateError,
        );
      },
    );

    test(
      'late Web ConfirmationResult.confirm after cancellation signs out late temporary UID and does not set verified state',
      () async {
        const phone = '+639171234567';
        final confirmCompleter = Completer<UserCredential>();

        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('123456'))
            .thenAnswer((_) => confirmCompleter.future);
        when(mockUserCredential.user).thenReturn(mockUser);
        when(mockUser.uid).thenReturn('late-web-signup-uid');
        when(mockUser.phoneNumber).thenReturn(phone);
        when(mockUser.providerData).thenReturn([]);
        when(mockUserDocSnap.exists).thenReturn(false);

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: true,
        );

        await service.sendPhoneVerification(phone);
        final verifyFuture = service.verifyPhoneForSignUp(
          rawPhoneNumber: phone,
          verificationCode: '123456',
        );
        await Future<void>.delayed(Duration.zero);
        verify(mockConfirmationResult.confirm('123456')).called(1);

        await service.cancelCitizenSignUp();
        verifyNever(mockAuth.signOut());

        currentAuthUser = mockUser;
        confirmCompleter.complete(mockUserCredential);

        await expectLater(verifyFuture, throwsStateError);
        verify(mockAuth.signOut()).called(1);
        expect(currentAuthUser, isNull);
      },
    );

    test(
      'late native signInWithCredential after cancellation signs out late temporary UID and ignores late Android verificationCompleted/codeSent callbacks',
      () async {
        const phone = '+639181112222';
        late PhoneCodeSent capturedCodeSent;
        late PhoneVerificationCompleted capturedCompleted;
        late PhoneCodeAutoRetrievalTimeout capturedTimeout;
        final signInCompleter = Completer<UserCredential>();

        when(
          mockAuth.verifyPhoneNumber(
            phoneNumber: phone,
            timeout: anyNamed('timeout'),
            forceResendingToken: anyNamed('forceResendingToken'),
            verificationCompleted: anyNamed('verificationCompleted'),
            verificationFailed: anyNamed('verificationFailed'),
            codeSent: anyNamed('codeSent'),
            codeAutoRetrievalTimeout: anyNamed('codeAutoRetrievalTimeout'),
          ),
        ).thenAnswer((invocation) async {
          capturedCodeSent =
              invocation.namedArguments[#codeSent] as PhoneCodeSent;
          capturedCompleted =
              invocation.namedArguments[#verificationCompleted]
                  as PhoneVerificationCompleted;
          capturedTimeout =
              invocation.namedArguments[#codeAutoRetrievalTimeout]
                  as PhoneCodeAutoRetrievalTimeout;
          capturedCodeSent('ver-native-1', 7);
        });
        when(mockAuth.signInWithCredential(any))
            .thenAnswer((_) => signInCompleter.future);
        when(mockUserCredential.user).thenReturn(mockUser);
        when(mockUser.uid).thenReturn('late-native-signup-uid');
        when(mockUser.phoneNumber).thenReturn(phone);

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: false,
        );

        await service.sendPhoneVerification(phone);
        final verifyFuture = service.verifyPhoneForSignUp(
          rawPhoneNumber: phone,
          verificationCode: '654321',
        );
        await Future<void>.delayed(Duration.zero);
        verify(mockAuth.signInWithCredential(any)).called(1);

        await service.cancelCitizenSignUp();

        capturedCompleted(
          PhoneAuthProvider.credential(
            verificationId: 'late-auto-id',
            smsCode: '000000',
          ),
        );
        capturedTimeout('late-timeout-id');
        expect(service.hasInstantVerification, isFalse);

        currentAuthUser = mockUser;
        signInCompleter.complete(mockUserCredential);

        await expectLater(verifyFuture, throwsStateError);
        verify(mockAuth.signOut()).called(1);
        expect(currentAuthUser, isNull);
      },
    );

    test(
      'cancelCitizenSignUp serialized before immediate signInWithPhoneAndPassword does not sign out the new login',
      () async {
        const phone = '+639171234567';
        const loginEmail = '639171234567@auth.sugid.ph';
        final tempUser = MockUser();
        when(tempUser.uid).thenReturn('temp-signup-uid');
        when(tempUser.phoneNumber).thenReturn(phone);
        when(tempUser.providerData).thenReturn([]);
        when(tempUser.getIdTokenResult(any))
            .thenAnswer((_) async => mockTokenResult);

        final loginUser = MockUser();
        when(loginUser.uid).thenReturn('real-citizen-uid');
        when(loginUser.phoneNumber).thenReturn(phone);
        when(loginUser.displayName).thenReturn('Maria Santos');
        when(loginUser.getIdTokenResult(any))
            .thenAnswer((_) async => mockTokenResult);

        final tempCred = MockUserCredential();
        when(tempCred.user).thenReturn(tempUser);
        final loginCred = MockUserCredential();
        when(loginCred.user).thenReturn(loginUser);

        final signOutCompleter = Completer<void>();
        final events = <String>[];

        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
          currentAuthUser = tempUser;
          return tempCred;
        });
        when(mockUserDocSnap.exists).thenReturn(false);
        when(mockAuth.signOut()).thenAnswer((_) async {
          events.add('signOut:start');
          await signOutCompleter.future;
          currentAuthUser = null;
          events.add('signOut:end');
        });
        when(
          mockAuth.signInWithEmailAndPassword(
            email: loginEmail,
            password: 'Password123!',
          ),
        ).thenAnswer((_) async {
          events.add('signIn:start');
          currentAuthUser = loginUser;
          return loginCred;
        });

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: true,
        );

        await service.sendPhoneVerification(phone);
        await service.verifyPhoneForSignUp(
          rawPhoneNumber: phone,
          verificationCode: '123456',
        );

        when(mockUserDocSnap.exists).thenReturn(true);
        when(mockUserDocSnap.data()).thenReturn(<String, dynamic>{
          'uid': 'real-citizen-uid',
          'phoneNumber': phone,
          'fullName': 'Maria Santos',
          'barangay': 'Jaro - Democracia',
          'role': 'citizen',
          'isActive': true,
          'createdAt': Timestamp.fromDate(DateTime(2026, 10, 21)),
        });

        final cancelFuture = service.cancelCitizenSignUp();
        final loginFuture = service.signInWithPhoneAndPassword(
          rawPhoneNumber: phone,
          password: 'Password123!',
        );

        await Future<void>.delayed(Duration.zero);
        signOutCompleter.complete();

        await cancelFuture;
        final loggedInUser = await loginFuture;

        expect(events, equals(['signOut:start', 'signOut:end', 'signIn:start']));
        expect(loggedInUser.uid, 'real-citizen-uid');
        expect(currentAuthUser, equals(loginUser));
        verify(mockAuth.signOut()).called(1);
      },
    );

    test(
      'cancelCitizenPasswordReset does not cancel an active signup OTP session',
      () async {
        const phone = '+639171234567';
        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
          currentAuthUser = mockUser;
          return mockUserCredential;
        });
        when(mockUserCredential.user).thenReturn(mockUser);
        when(mockUser.uid).thenReturn('signup-only-uid');
        when(mockUser.phoneNumber).thenReturn(phone);
        when(mockUser.providerData).thenReturn([]);
        when(mockUserDocSnap.exists).thenReturn(false);

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: true,
        );

        await service.sendPhoneVerification(phone);
        await service.verifyPhoneForSignUp(
          rawPhoneNumber: phone,
          verificationCode: '123456',
        );

        await service.cancelCitizenPasswordReset();
        verifyNever(mockAuth.signOut());
        expect(currentAuthUser, equals(mockUser));

        await service.completeCitizenSignUp(
          fullName: 'Juan Dela Cruz',
          barangay: 'City Proper - Calle Real',
          password: 'Password123!',
        );
        verify(mockAuth.signOut()).called(1);
      },
    );

    testWidgets(
      'CitizenAccountScreen cleans up temporary signup session on AppBar back, system back (maybePop), and dispose without duplicate signOut',
      (tester) async {
        const phone = '+639171234567';
        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
          currentAuthUser = mockUser;
          return mockUserCredential;
        });
        when(mockUserCredential.user).thenReturn(mockUser);
        when(mockUser.uid).thenReturn('temp-signup-nav');
        when(mockUser.phoneNumber).thenReturn(phone);
        when(mockUser.providerData).thenReturn([]);
        when(mockUserDocSnap.exists).thenReturn(false);

        Future<void> runExitScenario(
          Future<void> Function(WidgetTester) triggerExit, {
          required bool expectReturnedToLauncher,
        }) async {
          currentAuthUser = null;
          clearInteractions(mockAuth);
          final service = FirebaseCitizenAuthService(
            auth: mockAuth,
            firestore: mockFirestore,
            isWebOverride: true,
          );
          final authProvider = AuthProvider(
            AuthService(useDemoSession: false),
            firebaseCitizenAuthService: service,
          );

          await tester.pumpWidget(
            ChangeNotifierProvider<AuthProvider>.value(
              value: authProvider,
              child: MaterialApp(
                key: UniqueKey(),
                home: Builder(
                  builder: (context) => Scaffold(
                    body: ElevatedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const CitizenAccountScreen(
                            start: CitizenAccountStart.signUp,
                          ),
                        ),
                      ),
                      child: const Text('Open signup'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Open signup'));
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(TextField).first, '0917 123 4567');
          await tester.tap(find.text('Send verification code'));
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(Pinput), '123456');
          await tester.tap(find.text('Verify phone number'));
          await tester.pumpAndSettle();
          expect(find.text('Complete your account'), findsOneWidget);
          expect(currentAuthUser, equals(mockUser));

          await triggerExit(tester);
          await tester.pumpAndSettle();

          if (expectReturnedToLauncher) {
            expect(find.text('Open signup'), findsOneWidget);
          }
          expect(currentAuthUser, isNull);
          verify(mockAuth.signOut()).called(1);
        }

        await runExitScenario(
          (t) => t.tap(find.byIcon(Icons.arrow_back)),
          expectReturnedToLauncher: true,
        );

        await runExitScenario(
          (t) async {
            final nav = t.state<NavigatorState>(find.byType(Navigator));
            await nav.maybePop();
          },
          expectReturnedToLauncher: true,
        );

        await runExitScenario(
          (t) => t.pumpWidget(const MaterialApp(home: SizedBox.shrink())),
          expectReturnedToLauncher: false,
        );
      },
    );

    testWidgets(
      'successful normal _signIn on CitizenAccountScreen followed by disposal does NOT sign out the authenticated citizen',
      (tester) async {
        const phone = '+639171234567';
        const loginEmail = '639171234567@auth.sugid.ph';

        when(mockUser.uid).thenReturn('citizen-signin-001');
        when(mockUser.phoneNumber).thenReturn(phone);
        when(mockUser.displayName).thenReturn('Elena Reyes');
        when(mockUserCredential.user).thenReturn(mockUser);
        when(mockUserDocSnap.exists).thenReturn(true);
        when(mockUserDocSnap.data()).thenReturn(<String, dynamic>{
          'uid': 'citizen-signin-001',
          'phoneNumber': phone,
          'fullName': 'Elena Reyes',
          'barangay': 'Jaro - Democracia',
          'role': 'citizen',
          'isActive': true,
          'createdAt': Timestamp.fromDate(DateTime(2026, 10, 21)),
        });
        when(
          mockAuth.signInWithEmailAndPassword(
            email: loginEmail,
            password: 'Password123!',
          ),
        ).thenAnswer((_) async {
          currentAuthUser = mockUser;
          return mockUserCredential;
        });

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: true,
        );
        final authProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: service,
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: authProvider,
            child: MaterialApp(
              home: const CitizenAccountScreen(
                start: CitizenAccountStart.signIn,
              ),
              routes: {
                '/citizen': (_) => const Scaffold(body: Text('Citizen Home')),
              },
            ),
          ),
        );

        await tester.enterText(find.byType(TextField).at(0), '0917 123 4567');
        await tester.enterText(find.byType(TextField).at(1), 'Password123!');
        await tester.tap(find.text('Sign in'));
        await tester.pumpAndSettle();

        expect(find.text('Citizen Home'), findsOneWidget);
        expect(authProvider.currentUser?.uid, 'citizen-signin-001');
        expect(currentAuthUser, equals(mockUser));
        verifyNever(mockAuth.signOut());
      },
    );

    testWidgets(
      'successful signup completion on CitizenAccountScreen preserves single intentional signOut with no duplicate on disposal',
      (tester) async {
        const phone = '+639171234567';
        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
          currentAuthUser = mockUser;
          return mockUserCredential;
        });
        when(mockUserCredential.user).thenReturn(mockUser);
        when(mockUser.uid).thenReturn('signup-complete-uid');
        when(mockUser.phoneNumber).thenReturn(phone);
        when(mockUser.providerData).thenReturn([]);
        when(mockUserDocSnap.exists).thenReturn(false);

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: mockFirestore,
          isWebOverride: true,
        );
        final authProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: service,
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: authProvider,
            child: MaterialApp(
              home: const CitizenAccountScreen(
                start: CitizenAccountStart.signUp,
              ),
              routes: {
                '/citizen/login': (_) =>
                    const Scaffold(body: Text('Citizen Login Route')),
              },
            ),
          ),
        );

        await tester.enterText(find.byType(TextField).first, '0917 123 4567');
        await tester.tap(find.text('Send verification code'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(Pinput), '123456');
        await tester.tap(find.text('Verify phone number'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Full name'),
          'Juan Dela Cruz',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Create password'),
          'Password123!',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Confirm password'),
          'Password123!',
        );
        await tester.ensureVisible(find.text('Create account'));
        await tester.tap(find.text('Create account'));
        await tester.pumpAndSettle();

        expect(find.text('Citizen Login Route'), findsOneWidget);
        expect(currentAuthUser, isNull);
        verify(mockAuth.signOut()).called(1);
      },
    );
  });
}
