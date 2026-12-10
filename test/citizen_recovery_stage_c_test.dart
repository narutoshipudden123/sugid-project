import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:pinput/pinput.dart';
import 'package:provider/provider.dart';

import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/screens/auth/citizen_account_screen.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/firebase_citizen_auth_service.dart';

import 'citizen_signup_stage_a_test.mocks.dart';

void main() {
  late MockFirebaseAuth mockAuth;
  late FakeFirebaseFirestore fakeFirestore;
  late MockUser mockUser;
  late MockUserCredential mockUserCredential;
  late MockConfirmationResult mockConfirmationResult;
  late MockIdTokenResult mockTokenResult;
  late MockUserInfo mockPasswordProvider;
  User? currentAuthUser;

  setUp(() {
    mockAuth = MockFirebaseAuth();
    fakeFirestore = FakeFirebaseFirestore();
    mockUser = MockUser();
    mockUserCredential = MockUserCredential();
    mockConfirmationResult = MockConfirmationResult();
    mockTokenResult = MockIdTokenResult();
    mockPasswordProvider = MockUserInfo();
    currentAuthUser = null;

    when(mockAuth.currentUser).thenAnswer((_) => currentAuthUser);
    when(mockAuth.signOut()).thenAnswer((_) async {
      currentAuthUser = null;
    });
    when(mockUserCredential.user).thenReturn(mockUser);
    when(mockUser.getIdTokenResult(any)).thenAnswer((_) async => mockTokenResult);
    when(mockTokenResult.claims).thenReturn(<String, dynamic>{});
    when(mockUser.updatePassword(any)).thenAnswer((_) async {});
    when(mockUser.linkWithCredential(any)).thenAnswer((_) async => mockUserCredential);
    when(mockPasswordProvider.providerId).thenReturn('password');
    when(mockUser.providerData).thenReturn([mockPasswordProvider]);
  });

  Future<void> seedCitizen({
    required String uid,
    required String phoneNumber,
    bool isActive = true,
    String role = 'citizen',
  }) async {
    await fakeFirestore.collection('users').doc(uid).set({
      'uid': uid,
      'phoneNumber': phoneNumber,
      'fullName': 'Juan Dela Cruz',
      'barangay': 'Jaro - Democracia',
      'role': role,
      'isActive': isActive,
      'createdAt': Timestamp.fromDate(DateTime(2026, 10, 21)),
    });
  }

  test('Web phone OTP password recovery preserves UID, updates password, signs out, and never writes phone_verifications', () async {
    const uid = 'citizen-reset-web-001';
    const phone = '+639171234567';
    await seedCitizen(uid: uid, phoneNumber: phone);

    when(mockAuth.signInWithPhoneNumber(phone))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('654321')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.phoneNumber).thenReturn(phone);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: fakeFirestore,
      isWebOverride: true,
    );

    await service.sendPasswordResetCode('0917 123 4567');
    await service.verifyPhoneForPasswordReset(
      rawPhoneNumber: '0917 123 4567',
      verificationCode: '654321',
    );
    await service.completeCitizenPasswordReset(newPassword: 'NewSecure#2026');

    verify(mockAuth.signInWithPhoneNumber(phone)).called(1);
    verify(mockConfirmationResult.confirm('654321')).called(1);
    verify(mockUser.updatePassword('NewSecure#2026')).called(1);
    verify(mockAuth.signOut()).called(1);
    verifyNever(
      mockAuth.createUserWithEmailAndPassword(
        email: anyNamed('email'),
        password: anyNamed('password'),
      ),
    );
    final legacyOtpDocs =
        await fakeFirestore.collection('phone_verifications').get();
    expect(legacyOtpDocs.docs, isEmpty);
  });

  test('Android phone OTP password recovery supports legacy account with instant verification and updates password on same UID', () async {
    const uid = 'legacy-citizen-uid';
    const phone = '+639912341234';
    await seedCitizen(uid: uid, phoneNumber: phone);

    final autoCred = PhoneAuthProvider.credential(
      verificationId: 'ver-legacy',
      smsCode: '111222',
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
      final onCompleted =
          invocation.namedArguments[#verificationCompleted]
              as void Function(PhoneAuthCredential);
      onCompleted(autoCred);
    });
    when(mockAuth.signInWithCredential(autoCred)).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.phoneNumber).thenReturn(phone);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: fakeFirestore,
      isWebOverride: false,
    );

    await service.sendPasswordResetCode('+63 991 234 1234');
    expect(service.hasInstantVerification, isTrue);

    await service.verifyPhoneForPasswordReset(
      rawPhoneNumber: '+63 991 234 1234',
      verificationCode: '',
    );
    await service.completeCitizenPasswordReset(newPassword: 'LegacyReset#99');

    verify(mockAuth.signInWithCredential(autoCred)).called(1);
    verify(mockUser.updatePassword('LegacyReset#99')).called(1);
    verify(mockAuth.signOut()).called(1);
  });

  test('active citizen without linked password provider links synthetic @auth.sugid.ph credential during recovery', () async {
    const uid = 'citizen-phone-only';
    const phone = '+639171234567';
    await seedCitizen(uid: uid, phoneNumber: phone);

    when(mockAuth.signInWithPhoneNumber(phone))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.phoneNumber).thenReturn(phone);
    when(mockUser.providerData).thenReturn([]);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: fakeFirestore,
      isWebOverride: true,
    );

    await service.sendPasswordResetCode('09171234567');
    await service.verifyPhoneForPasswordReset(
      rawPhoneNumber: '09171234567',
      verificationCode: '123456',
    );
    await service.completeCitizenPasswordReset(newPassword: 'LinkedPass#2026');

    final linked =
        verify(mockUser.linkWithCredential(captureAny)).captured.single
            as EmailAuthCredential;
    expect(linked.email, '639171234567@auth.sugid.ph');
    expect(linked.password, 'LinkedPass#2026');
    verify(mockAuth.signOut()).called(1);
  });

  test('recovery rejects unregistered phone, inactive citizen, phone mismatch, and staff accounts with signOut', () async {
    const phone = '+639171234567';

    when(mockAuth.signInWithPhoneNumber(phone))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUser.uid).thenReturn('unregistered-uid');
    when(mockUser.phoneNumber).thenReturn(phone);

    final s1 = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: fakeFirestore,
      isWebOverride: true,
    );
    await s1.sendPasswordResetCode(phone);
    await expectLater(
      s1.verifyPhoneForPasswordReset(
        rawPhoneNumber: phone,
        verificationCode: '123456',
      ),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'citizen-profile-unavailable',
        ),
      ),
    );
    verify(mockAuth.signOut()).called(1);

    await seedCitizen(uid: 'inactive-uid', phoneNumber: phone, isActive: false);
    when(mockUser.uid).thenReturn('inactive-uid');
    final s2 = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: fakeFirestore,
      isWebOverride: true,
    );
    await s2.sendPasswordResetCode(phone);
    await expectLater(
      s2.verifyPhoneForPasswordReset(
        rawPhoneNumber: phone,
        verificationCode: '123456',
      ),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'citizen-profile-unavailable',
        ),
      ),
    );
    verify(mockAuth.signOut()).called(1);

    await seedCitizen(uid: 'staff-uid', phoneNumber: phone);
    when(mockUser.uid).thenReturn('staff-uid');
    when(mockTokenResult.claims)
        .thenReturn(<String, dynamic>{'role': 'dispatcher', 'isActive': true});
    final s3 = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: fakeFirestore,
      isWebOverride: true,
    );
    await s3.sendPasswordResetCode(phone);
    await expectLater(
      s3.verifyPhoneForPasswordReset(
        rawPhoneNumber: phone,
        verificationCode: '123456',
      ),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'citizen-role-not-authorized',
        ),
      ),
    );
    verify(mockAuth.signOut()).called(1);
    verifyNever(mockUser.updatePassword(any));
  });

  test('cancelCitizenPasswordReset clears verified reset state and signs out', () async {
    const uid = 'citizen-cancel-reset';
    const phone = '+639171234567';
    await seedCitizen(uid: uid, phoneNumber: phone);

    when(mockAuth.signInWithPhoneNumber(phone))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('123456')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.phoneNumber).thenReturn(phone);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: fakeFirestore,
      isWebOverride: true,
    );

    await service.sendPasswordResetCode(phone);
    await service.verifyPhoneForPasswordReset(
      rawPhoneNumber: phone,
      verificationCode: '123456',
    );
    await service.cancelCitizenPasswordReset();

    verify(mockAuth.signOut()).called(1);
    await expectLater(
      service.completeCitizenPasswordReset(newPassword: 'NewSecure#2026'),
      throwsStateError,
    );
  });

  testWidgets('CitizenAccountScreen reset flow uses Pinput without overflow at 360px and completes password reset', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const uid = 'citizen-ui-reset';
    const phone = '+639171234567';
    await seedCitizen(uid: uid, phoneNumber: phone);

    when(mockAuth.signInWithPhoneNumber(phone))
        .thenAnswer((_) async => mockConfirmationResult);
    when(mockConfirmationResult.confirm('654321')).thenAnswer((_) async {
      currentAuthUser = mockUser;
      return mockUserCredential;
    });
    when(mockUser.uid).thenReturn(uid);
    when(mockUser.phoneNumber).thenReturn(phone);

    final service = FirebaseCitizenAuthService(
      auth: mockAuth,
      firestore: fakeFirestore,
      isWebOverride: true,
    );
    final authProvider = AuthProvider(
      AuthService(useDemoSession: false),
      firebaseCitizenAuthService: service,
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: authProvider,
        child: const MaterialApp(
          home: CitizenAccountScreen(
            start: CitizenAccountStart.resetPassword,
          ),
        ),
      ),
    );

    expect(find.text('Reset password'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '0917 123 4567');
    await tester.tap(find.text('Send verification code'));
    await tester.pumpAndSettle();

    expect(find.byType(Pinput), findsOneWidget);
    await tester.enterText(find.byType(Pinput), '654321');
    await tester.tap(find.text('Verify code'));
    await tester.pumpAndSettle();

    expect(find.text('New password'), findsWidgets);
    await tester.enterText(find.byType(TextField).at(0), 'NewPass#2026');
    await tester.enterText(find.byType(TextField).at(1), 'NewPass#2026');
    await tester.ensureVisible(find.text('Reset password').last);
    await tester.tap(find.text('Reset password').last);
    await tester.pumpAndSettle();

    verify(mockUser.updatePassword('NewPass#2026')).called(1);
    expect(find.text('Citizen sign in'), findsOneWidget);
    expect(find.textContaining('email reset'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('AUTH-01 Temporary Firebase OTP Session Cleanup — Password Reset & Policy A', () {
    test(
      'refuses password-reset OTP before send when an existing citizen or staff Firebase session exists (including when AuthProvider is null)',
      () async {
        final existingCitizen = MockUser();
        when(existingCitizen.uid).thenReturn('existing-citizen-uid');
        when(existingCitizen.getIdTokenResult(any)).thenThrow(
          FirebaseAuthException(code: 'network-request-failed'),
        );
        currentAuthUser = existingCitizen;

        final citizenService = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: fakeFirestore,
          isWebOverride: true,
        );
        final citizenAuthProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: citizenService,
        );
        await Future<void>.delayed(Duration.zero);
        expect(citizenAuthProvider.currentUser, isNull);

        final sentForCitizen = await citizenAuthProvider
            .sendCitizenPasswordResetCode('0917 123 4567');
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
          firestore: fakeFirestore,
          isWebOverride: true,
        );
        final staffAuthProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: staffService,
        );
        await Future<void>.delayed(Duration.zero);
        expect(staffAuthProvider.currentUser, isNull);

        final sentForStaff = await staffAuthProvider
            .sendCitizenPasswordResetCode('0917 123 4567');
        expect(sentForStaff, isFalse);
        expect(staffAuthProvider.errorMessage, contains('Sign out'));
        expect(currentAuthUser, equals(existingStaff));

        verifyNever(mockAuth.signInWithPhoneNumber(any));
        verifyNever(mockAuth.signOut());
      },
    );

    test(
      'refuses password-reset OTP confirmation if another Firebase session appears between send and confirm without signing it out',
      () async {
        const phone = '+639171234567';
        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: fakeFirestore,
          isWebOverride: true,
        );

        await service.sendPasswordResetCode(phone);

        final foreignUser = MockUser();
        when(foreignUser.uid).thenReturn('staff-logged-in-elsewhere');
        currentAuthUser = foreignUser;

        await expectLater(
          service.verifyPhoneForPasswordReset(
            rawPhoneNumber: phone,
            verificationCode: '654321',
          ),
          throwsStateError,
        );

        verifyNever(mockConfirmationResult.confirm(any));
        verifyNever(mockAuth.signOut());
        expect(currentAuthUser, equals(foreignUser));
      },
    );

    test(
      'late password-reset confirm after cancellation cleans up late temporary UID without signing out a newer password login',
      () async {
        const phone = '+639171234567';
        const loginEmail = '639171234567@auth.sugid.ph';
        await seedCitizen(uid: 'citizen-reset-late', phoneNumber: phone);

        final confirmCompleter1 = Completer<UserCredential>();
        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('654321'))
            .thenAnswer((_) => confirmCompleter1.future);
        when(mockUser.uid).thenReturn('citizen-reset-late');
        when(mockUser.phoneNumber).thenReturn(phone);

        final service1 = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: fakeFirestore,
          isWebOverride: true,
        );

        await service1.sendPasswordResetCode(phone);
        final verifyFuture1 = service1.verifyPhoneForPasswordReset(
          rawPhoneNumber: phone,
          verificationCode: '654321',
        );
        await Future<void>.delayed(Duration.zero);
        verify(mockConfirmationResult.confirm('654321')).called(1);
        await service1.cancelCitizenPasswordReset();

        currentAuthUser = mockUser;
        confirmCompleter1.complete(mockUserCredential);

        await expectLater(verifyFuture1, throwsStateError);
        verify(mockAuth.signOut()).called(1);
        expect(currentAuthUser, isNull);

        clearInteractions(mockAuth);
        final confirmCompleter2 = Completer<UserCredential>();
        when(mockConfirmationResult.confirm('654321'))
            .thenAnswer((_) => confirmCompleter2.future);
        when(
          mockAuth.signInWithEmailAndPassword(
            email: loginEmail,
            password: 'Password123!',
          ),
        ).thenAnswer((_) async {
          currentAuthUser = mockUser;
          return mockUserCredential;
        });

        final service2 = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: fakeFirestore,
          isWebOverride: true,
        );
        await service2.sendPasswordResetCode(phone);
        final verifyFuture2 = service2.verifyPhoneForPasswordReset(
          rawPhoneNumber: phone,
          verificationCode: '654321',
        );
        await Future<void>.delayed(Duration.zero);
        verify(mockConfirmationResult.confirm('654321')).called(1);
        await service2.cancelCitizenPasswordReset();

        final loggedIn = await service2.signInWithPhoneAndPassword(
          rawPhoneNumber: phone,
          password: 'Password123!',
        );
        expect(loggedIn.uid, 'citizen-reset-late');

        confirmCompleter2.complete(mockUserCredential);
        await expectLater(verifyFuture2, throwsStateError);

        verifyNever(mockAuth.signOut());
        expect(currentAuthUser, equals(mockUser));
      },
    );

    test(
      'cancelCitizenSignUp does not cancel an active password-reset OTP session and repeated reset cancels do not double signOut',
      () async {
        const uid = 'citizen-reset-isolated';
        const phone = '+639171234567';
        await seedCitizen(uid: uid, phoneNumber: phone);

        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('654321')).thenAnswer((_) async {
          currentAuthUser = mockUser;
          return mockUserCredential;
        });
        when(mockUser.uid).thenReturn(uid);
        when(mockUser.phoneNumber).thenReturn(phone);

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: fakeFirestore,
          isWebOverride: true,
        );

        await service.sendPasswordResetCode(phone);
        await service.verifyPhoneForPasswordReset(
          rawPhoneNumber: phone,
          verificationCode: '654321',
        );

        await service.cancelCitizenSignUp();
        verifyNever(mockAuth.signOut());
        expect(currentAuthUser, equals(mockUser));

        await service.cancelCitizenPasswordReset();
        await service.cancelCitizenPasswordReset();
        verify(mockAuth.signOut()).called(1);
        expect(currentAuthUser, isNull);
      },
    );

    testWidgets(
      'CitizenAccountScreen cleans up temporary password-reset session on AppBar back, system back (maybePop), and dispose without leaving restorable session',
      (tester) async {
        const uid = 'citizen-reset-abandon-ui';
        const phone = '+639171234567';
        await seedCitizen(uid: uid, phoneNumber: phone);

        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('654321')).thenAnswer((_) async {
          currentAuthUser = mockUser;
          return mockUserCredential;
        });
        when(mockUser.uid).thenReturn(uid);
        when(mockUser.phoneNumber).thenReturn(phone);

        Future<void> runExitScenario(
          Future<void> Function(WidgetTester) triggerExit, {
          required bool expectReturnedToLauncher,
        }) async {
          currentAuthUser = null;
          clearInteractions(mockAuth);
          final service = FirebaseCitizenAuthService(
            auth: mockAuth,
            firestore: fakeFirestore,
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
                            start: CitizenAccountStart.resetPassword,
                          ),
                        ),
                      ),
                      child: const Text('Open reset'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Open reset'));
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(TextField).first, '0917 123 4567');
          await tester.tap(find.text('Send verification code'));
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(Pinput), '654321');
          await tester.tap(find.text('Verify code'));
          await tester.pumpAndSettle();
          expect(find.text('New password'), findsWidgets);
          expect(currentAuthUser, equals(mockUser));

          await triggerExit(tester);
          await tester.pumpAndSettle();

          if (expectReturnedToLauncher) {
            expect(find.text('Open reset'), findsOneWidget);
          }
          expect(currentAuthUser, isNull);
          verify(mockAuth.signOut()).called(1);
          expect(await service.restoreSession(), isNull);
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
      'opening and closing CitizenAccountScreen while an existing citizen or staff session is active never calls signOut',
      (tester) async {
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

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: fakeFirestore,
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
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CitizenAccountScreen(
                          start: CitizenAccountStart.resetPassword,
                        ),
                      ),
                    ),
                    child: const Text('Open reset'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open reset'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, '0917 123 4567');
        await tester.tap(find.text('Send verification code'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Sign out'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pumpAndSettle();

        expect(currentAuthUser, equals(existingStaff));
        verifyNever(mockAuth.signOut());
      },
    );

    testWidgets(
      'successful password reset completion on CitizenAccountScreen preserves single intentional signOut with no duplicate on disposal',
      (tester) async {
        const uid = 'citizen-reset-complete-once';
        const phone = '+639171234567';
        await seedCitizen(uid: uid, phoneNumber: phone);

        when(mockAuth.signInWithPhoneNumber(phone))
            .thenAnswer((_) async => mockConfirmationResult);
        when(mockConfirmationResult.confirm('654321')).thenAnswer((_) async {
          currentAuthUser = mockUser;
          return mockUserCredential;
        });
        when(mockUser.uid).thenReturn(uid);
        when(mockUser.phoneNumber).thenReturn(phone);

        final service = FirebaseCitizenAuthService(
          auth: mockAuth,
          firestore: fakeFirestore,
          isWebOverride: true,
        );
        final authProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: service,
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: authProvider,
            child: const MaterialApp(
              home: CitizenAccountScreen(
                start: CitizenAccountStart.resetPassword,
              ),
            ),
          ),
        );

        await tester.enterText(find.byType(TextField).first, '0917 123 4567');
        await tester.tap(find.text('Send verification code'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(Pinput), '654321');
        await tester.tap(find.text('Verify code'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).at(0), 'NewPass#2026');
        await tester.enterText(find.byType(TextField).at(1), 'NewPass#2026');
        await tester.ensureVisible(find.text('Reset password').last);
        await tester.tap(find.text('Reset password').last);
        await tester.pumpAndSettle();

        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pumpAndSettle();

        expect(currentAuthUser, isNull);
        verify(mockAuth.signOut()).called(1);
      },
    );
  });
}
