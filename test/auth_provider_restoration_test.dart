import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:mockito/annotations.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'dart:async';

import 'package:sugid/config/constants.dart';
import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/firebase_citizen_auth_service.dart';
import 'package:sugid/services/firebase_staff_auth_service.dart';
import 'package:sugid/models/user_model.dart';
import 'auth_provider_restoration_test.mocks.dart';

@GenerateMocks([
  FirebaseCitizenAuthService,
  FirebaseStaffAuthService,
])
void main() {
  late MockFirebaseCitizenAuthService mockCitizenAuthService;
  late MockFirebaseStaffAuthService mockStaffAuthService;
  late TestAuthService testAuthService;

  setUp(() {
    mockCitizenAuthService = MockFirebaseCitizenAuthService();
    mockStaffAuthService = MockFirebaseStaffAuthService();
    testAuthService = TestAuthService();
  });

  AuthProvider createAuthProvider() {
    return AuthProvider(
      testAuthService,
      firebaseCitizenAuthService: mockCitizenAuthService,
      firebaseStaffAuthService: mockStaffAuthService,
    );
  }

  tearDown(() async {
    await testAuthService.signOut();
  });

  test('Active citizen restores successfully and becomes current user', () async {
    final citizen = UserModel(
      uid: 'citizen-001',
      email: 'citizen@test.com',
      fullName: 'Test Citizen',
      role: 'citizen',
      isActive: true,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(null));

    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(citizen));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(mockStaffAuthService.restoreSession(forceRefresh: true)).called(1);
    verify(mockCitizenAuthService.restoreSession()).called(1);
    verifyNever(mockStaffAuthService.signOut());
    verifyNever(mockCitizenAuthService.signOut());
    expect(authProvider.currentUser, equals(citizen));
    expect(authProvider.isCitizen, isTrue);
  });

  test('Active staff restores successfully and becomes current user', () async {
    final dispatcher = UserModel(
      uid: 'disp-001',
      email: 'dispatcher@test.com',
      fullName: 'Test Dispatcher',
      role: 'dispatcher',
      department: 'ICER',
      isActive: true,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(dispatcher));

    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(null));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(mockStaffAuthService.restoreSession(forceRefresh: true)).called(1);
    verifyNever(mockCitizenAuthService.restoreSession());
    verifyNever(mockStaffAuthService.signOut());
    expect(authProvider.currentUser, equals(dispatcher));
    expect(authProvider.isDispatcher, isTrue);
  });

  test('Inactive staff is rejected and cannot fall through to citizen restoration', () async {
    final inactiveStaff = UserModel(
      uid: 'disp-inactive',
      email: 'inactive@test.com',
      fullName: 'Inactive Staff',
      role: 'dispatcher',
      isActive: false,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(inactiveStaff));

    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(null));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(mockStaffAuthService.restoreSession(forceRefresh: true)).called(1);
    verify(
      mockStaffAuthService.signOut(expectedUid: inactiveStaff.uid),
    ).called(1);
    verifyNever(mockCitizenAuthService.restoreSession());
    verifyNever(
      mockCitizenAuthService.signOut(expectedUid: anyNamed('expectedUid')),
    );
    expect(authProvider.currentUser, isNull);
  });

  test('Staff restoration throws transient exception - no global signOut called', () async {
    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenThrow(FirebaseAuthException(code: 'network-request-failed', message: 'Network error'));

    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(null));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verifyNever(mockStaffAuthService.signOut());
    verifyNever(mockCitizenAuthService.signOut());
    expect(authProvider.currentUser, isNull);
    expect(authProvider.errorMessage, isNotNull);
  });

  test('Citizen restoration throws transient exception - no global signOut called', () async {
    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(null));

    when(mockCitizenAuthService.restoreSession())
        .thenThrow(FirebaseAuthException(code: 'unavailable', message: 'Service unavailable'));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verifyNever(
      mockStaffAuthService.signOut(expectedUid: anyNamed('expectedUid')),
    );
    verifyNever(
      mockCitizenAuthService.signOut(expectedUid: anyNamed('expectedUid')),
    );
    expect(authProvider.currentUser, isNull);
    expect(authProvider.errorMessage, isNotNull);
  });

  test('Staff restoration throws transient exception but valid citizen restoration succeeds', () async {
    final citizen = UserModel(
      uid: 'citizen-001',
      email: 'citizen@test.com',
      fullName: 'Test Citizen',
      role: 'citizen',
      isActive: true,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenThrow(FirebaseAuthException(code: 'network-request-failed', message: 'Network error'));

    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(citizen));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(mockStaffAuthService.restoreSession(forceRefresh: true)).called(1);
    verify(mockCitizenAuthService.restoreSession()).called(1);
    verifyNever(mockStaffAuthService.signOut());
    verifyNever(mockCitizenAuthService.signOut());
    expect(authProvider.currentUser, equals(citizen));
    expect(authProvider.isCitizen, isTrue);
    expect(authProvider.errorMessage, isNull);
  });

  test('Staff and citizen restoration both throw transient errors; local authentication remains null', () async {
    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenThrow(FirebaseAuthException(code: 'network-request-failed', message: 'Network error'));

    when(mockCitizenAuthService.restoreSession())
        .thenThrow(FirebaseAuthException(code: 'unavailable', message: 'Service unavailable'));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(mockStaffAuthService.restoreSession(forceRefresh: true)).called(1);
    verify(mockCitizenAuthService.restoreSession()).called(1);
    verifyNever(mockStaffAuthService.signOut());
    verifyNever(mockCitizenAuthService.signOut());
    expect(authProvider.currentUser, isNull);
    expect(authProvider.errorMessage, isNotNull);
  });

  test('Active staff takes precedence; citizen restoration is not invoked', () async {
    final dispatcher = UserModel(
      uid: 'disp-001',
      email: 'dispatcher@test.com',
      fullName: 'Test Dispatcher',
      role: 'dispatcher',
      department: 'ICER',
      isActive: true,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(dispatcher));

    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(null));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(mockStaffAuthService.restoreSession(forceRefresh: true)).called(1);
    verifyNever(mockCitizenAuthService.restoreSession());
    verifyNever(mockStaffAuthService.signOut());
    expect(authProvider.currentUser, equals(dispatcher));
    expect(authProvider.isDispatcher, isTrue);
  });

  test('Inactive staff triggers the intended sign-out behavior', () async {
    final inactiveStaff = UserModel(
      uid: 'disp-inactive',
      email: 'inactive@test.com',
      fullName: 'Inactive Staff',
      role: 'admin',
      isActive: false,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(inactiveStaff));

    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(null));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(mockStaffAuthService.restoreSession(forceRefresh: true)).called(1);
    verify(
      mockStaffAuthService.signOut(expectedUid: inactiveStaff.uid),
    ).called(1);
    verifyNever(mockCitizenAuthService.restoreSession());
    verifyNever(
      mockCitizenAuthService.signOut(expectedUid: anyNamed('expectedUid')),
    );
    expect(authProvider.currentUser, isNull);
  });

  test('Staff restoration failure does not cause misclassification as citizen', () async {
    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenThrow(FirebaseAuthException(code: 'internal-error', message: 'Internal error'));

    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(null));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(mockStaffAuthService.restoreSession(forceRefresh: true)).called(1);
    verify(mockCitizenAuthService.restoreSession()).called(1);
    verifyNever(mockStaffAuthService.signOut());
    verifyNever(mockCitizenAuthService.signOut());
    expect(authProvider.currentUser, isNull);
    expect(authProvider.isAuthenticated, isFalse);
    expect(authProvider.userRole, isNull);
    expect(authProvider.isCitizen, isFalse);
    expect(authProvider.isDispatcher, isFalse);
    expect(authProvider.isAdmin, isFalse);
    expect(authProvider.isAgency, isFalse);
  });

  test('Missing or false isActive claim is rejected by actual staff authentication validation', () async {
    final staffFalse = UserModel(
      uid: 'disp-false',
      email: 'false@test.com',
      fullName: 'False Staff',
      role: 'dispatcher',
      isActive: false,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(staffFalse));
    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(null));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(
      mockStaffAuthService.signOut(expectedUid: staffFalse.uid),
    ).called(1);
    expect(authProvider.currentUser, isNull);

    reset(mockStaffAuthService);
    reset(mockCitizenAuthService);

    final staffTrue = UserModel(
      uid: 'disp-true',
      email: 'true@test.com',
      fullName: 'True Staff',
      role: 'dispatcher',
      isActive: true,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(staffTrue));
    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(null));

    final authProvider2 = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verifyNever(mockStaffAuthService.signOut());
    expect(authProvider2.currentUser, equals(staffTrue));
  });

  test('Agency staff with legacy short-code department is rejected during login (not restoration)', () async {
    final legacyBfpAgency = UserModel(
      uid: 'agency-bfp',
      email: 'bfp@test.com',
      fullName: 'BFP Agency',
      role: 'agency',
      department: 'BFP',
      isActive: true,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(null));
    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(null));
    when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
        .thenAnswer((_) => Future.value(legacyBfpAgency));
    when(
      mockStaffAuthService.signOut(expectedUid: anyNamed('expectedUid')),
    ).thenAnswer((_) => Future.value());

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    final result = await authProvider.loginStaffRbac(
      emailOrBadge: 'bfp@test.com',
      password: 'password123',
      agency: 'BFP Operations',
      role: 'agency',
    );

    expect(result, isFalse);
    expect(authProvider.currentUser, isNull);
    verify(
      mockStaffAuthService.signOut(expectedUid: legacyBfpAgency.uid),
    ).called(1);
    expect(authProvider.errorMessage, contains('not authorized'));
  });

  test('Inactive staff cannot accept citizenship through fallback', () async {
    final inactiveAdmin = UserModel(
      uid: 'admin-inactive',
      email: 'inactive-admin@test.com',
      fullName: 'Inactive Admin',
      role: 'admin',
      isActive: false,
      createdAt: DateTime.now(),
    );

    when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
        .thenAnswer((_) => Future.value(inactiveAdmin));

    when(mockCitizenAuthService.restoreSession())
        .thenAnswer((_) => Future.value(UserModel(
          uid: 'citizen-001',
          email: 'citizen@test.com',
          fullName: 'Test Citizen',
          role: 'citizen',
          isActive: true,
          createdAt: DateTime.now(),
        )));

    final authProvider = createAuthProvider();
    await Future<void>.delayed(Duration.zero);

    verify(
      mockStaffAuthService.signOut(expectedUid: inactiveAdmin.uid),
    ).called(1);
    verifyNever(mockCitizenAuthService.restoreSession());
    verifyNever(
      mockCitizenAuthService.signOut(expectedUid: anyNamed('expectedUid')),
    );
    expect(authProvider.currentUser, isNull);
  });

  group('Shared FirebaseAuth session preservation', () {
    test('Transient errors do not call signOut on citizen service', () async {
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenThrow(FirebaseAuthException(code: 'network-request-failed', message: 'Network error'));

      when(mockCitizenAuthService.restoreSession())
          .thenThrow(FirebaseAuthException(code: 'unavailable', message: 'Service unavailable'));

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      verifyNever(
        mockStaffAuthService.signOut(expectedUid: anyNamed('expectedUid')),
      );
      verifyNever(
        mockCitizenAuthService.signOut(expectedUid: anyNamed('expectedUid')),
      );
      expect(authProvider.currentUser, isNull);
      expect(authProvider.errorMessage, isNotNull);
    });

    test('Inactive staff calls signOut for that service only', () async {
      final inactiveStaff = UserModel(
        uid: 'disp-inactive',
        email: 'inactive@test.com',
        fullName: 'Inactive Staff',
        role: 'dispatcher',
        isActive: false,
        createdAt: DateTime.now(),
      );

      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) => Future.value(inactiveStaff));

      when(mockCitizenAuthService.restoreSession())
          .thenAnswer((_) => Future.value(null));

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      verify(
        mockStaffAuthService.signOut(expectedUid: inactiveStaff.uid),
      ).called(1);
      verifyNever(
        mockCitizenAuthService.signOut(expectedUid: anyNamed('expectedUid')),
      );
      expect(authProvider.currentUser, isNull);
    });

    test('Transient errors preserve Firebase session for potential retry', () async {

      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));

      when(mockCitizenAuthService.restoreSession())
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      verifyNever(mockStaffAuthService.signOut());
      verifyNever(mockCitizenAuthService.signOut());

      expect(authProvider.currentUser, isNull);
      expect(authProvider.errorMessage, isNotNull);
    });
  });

  group('BUG-010 Strict Canonical Agency Validation', () {
    void stubEmptyRestoration() {
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) => Future.value(null));
      when(mockCitizenAuthService.restoreSession())
          .thenAnswer((_) => Future.value(null));
      when(
        mockStaffAuthService.signOut(expectedUid: anyNamed('expectedUid')),
      ).thenAnswer((_) => Future.value());
    }

    UserModel makeAgencyUser({
      String? department,
      bool isActive = true,
      String uid = 'agency-user-1',
    }) {
      return UserModel(
        uid: uid,
        email: 'agency@iloilo.gov.ph',
        fullName: department ?? 'Agency Responder',
        role: 'agency',
        department: department,
        isActive: isActive,
        createdAt: DateTime(2026, 1, 1),
      );
    }

    test('AppConstants.canonicalAgencies contains the exact six canonical agency names', () {
      expect(
        AppConstants.canonicalAgencies,
        equals(const <String>[
          'Bureau of Fire Protection (BFP Iloilo)',
          'Iloilo City Emergency Response (ICER)',
          'Philippine National Police (ICPO)',
          'CDRRMO Iloilo Operations Center',
          'MORE Electric Power Corp (Technical)',
          'Philippine Red Cross - Iloilo Chapter',
        ]),
      );
    });

    for (final canonicalAgency in AppConstants.canonicalAgencies) {
      test('accepts active canonical agency via staff login path: "$canonicalAgency"', () async {
        stubEmptyRestoration();
        final agencyUser = makeAgencyUser(department: canonicalAgency);
        when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
            .thenAnswer((_) => Future.value(agencyUser));

        final authProvider = createAuthProvider();
        await Future<void>.delayed(Duration.zero);

        final ok = await authProvider.loginStaffRbac(
          emailOrBadge: 'agency@iloilo.gov.ph',
          password: 'password123',
          agency: '',
          role: 'staff',
        );

        expect(ok, isTrue);
        expect(authProvider.currentUser, equals(agencyUser));
        expect(authProvider.currentUser?.department, canonicalAgency);
        verifyNever(mockStaffAuthService.signOut());
      });

      test('accepts active canonical agency via direct agency role with matching agency: "$canonicalAgency"', () async {
        stubEmptyRestoration();
        final agencyUser = makeAgencyUser(department: canonicalAgency);
        when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
            .thenAnswer((_) => Future.value(agencyUser));

        final authProvider = createAuthProvider();
        await Future<void>.delayed(Duration.zero);

        final ok = await authProvider.loginStaffRbac(
          emailOrBadge: 'agency@iloilo.gov.ph',
          password: 'password123',
          agency: canonicalAgency,
          role: 'agency',
        );

        expect(ok, isTrue);
        expect(authProvider.currentUser, equals(agencyUser));
        verifyNever(mockStaffAuthService.signOut());
      });
    }

    final invalidAgencyDepartments = <String, String?>{
      'missing agency claim (null)': null,
      'empty agency claim': '',
      'whitespace-only agency claim': '   ',
      'unrecognized agency name': 'Unknown Rescue Unit',
      'legacy short-code ICER': 'ICER',
      'legacy short-code BFP': 'BFP',
    };

    for (final entry in invalidAgencyDepartments.entries) {
      test('rejects and signs out agency with ${entry.key} even when role is staff', () async {
        stubEmptyRestoration();
        final invalidAgencyUser = makeAgencyUser(department: entry.value);
        when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
            .thenAnswer((_) => Future.value(invalidAgencyUser));

        final authProvider = createAuthProvider();
        await Future<void>.delayed(Duration.zero);

        final ok = await authProvider.loginStaffRbac(
          emailOrBadge: 'agency@iloilo.gov.ph',
          password: 'password123',
          agency: '',
          role: 'staff',
        );

        expect(ok, isFalse);
        expect(authProvider.currentUser, isNull);
        verify(
          mockStaffAuthService.signOut(expectedUid: invalidAgencyUser.uid),
        ).called(1);
        expect(authProvider.errorMessage, contains('not authorized'));
      });
    }

    test('rejects and signs out when requested agency does not match authenticated canonical agency', () async {
      stubEmptyRestoration();
      final icerUser = makeAgencyUser(
        department: 'Iloilo City Emergency Response (ICER)',
      );
      when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
          .thenAnswer((_) => Future.value(icerUser));

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      final ok = await authProvider.loginStaffRbac(
        emailOrBadge: 'icer@iloilo.gov.ph',
        password: 'password123',
        agency: 'Bureau of Fire Protection (BFP Iloilo)',
        role: 'agency',
      );

      expect(ok, isFalse);
      expect(authProvider.currentUser, isNull);
      verify(
        mockStaffAuthService.signOut(expectedUid: icerUser.uid),
      ).called(1);
      expect(authProvider.errorMessage, contains('not authorized'));
    });

    test('rejects and signs out inactive canonical agency account', () async {
      stubEmptyRestoration();
      final inactiveAgency = makeAgencyUser(
        department: 'Bureau of Fire Protection (BFP Iloilo)',
        isActive: false,
      );
      when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
          .thenAnswer((_) => Future.value(inactiveAgency));

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      final ok = await authProvider.loginStaffRbac(
        emailOrBadge: 'bfp@iloilo.gov.ph',
        password: 'password123',
        agency: '',
        role: 'staff',
      );

      expect(ok, isFalse);
      expect(authProvider.currentUser, isNull);
      verify(
        mockStaffAuthService.signOut(expectedUid: inactiveAgency.uid),
      ).called(1);
      expect(authProvider.errorMessage, contains('deactivated'));
    });

    test('restores active canonical agency session and rejects legacy short-code agency on restore', () async {
      final canonicalAgency = makeAgencyUser(
        department: 'Philippine National Police (ICPO)',
      );
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) => Future.value(canonicalAgency));
      when(mockCitizenAuthService.restoreSession())
          .thenAnswer((_) => Future.value(null));

      final validProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      expect(validProvider.currentUser, equals(canonicalAgency));
      verifyNever(
        mockStaffAuthService.signOut(expectedUid: anyNamed('expectedUid')),
      );

      final legacyAgency = makeAgencyUser(department: 'ICER');
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) => Future.value(legacyAgency));
      when(
        mockStaffAuthService.signOut(expectedUid: anyNamed('expectedUid')),
      ).thenAnswer((_) => Future.value());

      final legacyProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      expect(legacyProvider.currentUser, isNull);
      verify(
        mockStaffAuthService.signOut(expectedUid: legacyAgency.uid),
      ).called(1);
      verifyNever(mockCitizenAuthService.restoreSession());
    });

    test('dispatcher authentication remains unaffected and does not require an agency claim', () async {
      stubEmptyRestoration();
      final dispatcher = UserModel(
        uid: 'disp-001',
        email: 'dispatcher@iloilo.gov.ph',
        fullName: 'Dispatcher One',
        role: 'dispatcher',
        department: null,
        isActive: true,
        createdAt: DateTime(2026, 1, 1),
      );
      when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
          .thenAnswer((_) => Future.value(dispatcher));

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      final staffOk = await authProvider.loginStaffRbac(
        emailOrBadge: 'dispatcher@iloilo.gov.ph',
        password: 'password123',
        agency: '',
        role: 'staff',
      );
      expect(staffOk, isTrue);
      expect(authProvider.currentUser, equals(dispatcher));

      final directOk = await authProvider.loginStaffRbac(
        emailOrBadge: 'dispatcher@iloilo.gov.ph',
        password: 'password123',
        agency: '',
        role: 'dispatcher',
      );
      expect(directOk, isTrue);
      expect(authProvider.currentUser, equals(dispatcher));
      verifyNever(mockStaffAuthService.signOut());
    });

    test('admin authentication remains unaffected and does not require an agency claim', () async {
      stubEmptyRestoration();
      final admin = UserModel(
        uid: 'admin-001',
        email: 'admin@iloilo.gov.ph',
        fullName: 'System Admin',
        role: 'admin',
        department: 'Executive CDRRMO Council',
        isActive: true,
        createdAt: DateTime(2026, 1, 1),
      );
      when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
          .thenAnswer((_) => Future.value(admin));

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      final staffOk = await authProvider.loginStaffRbac(
        emailOrBadge: 'admin@iloilo.gov.ph',
        password: 'password123',
        agency: '',
        role: 'staff',
      );
      expect(staffOk, isTrue);
      expect(authProvider.currentUser, equals(admin));

      final directOk = await authProvider.loginStaffRbac(
        emailOrBadge: 'admin@iloilo.gov.ph',
        password: 'password123',
        agency: '',
        role: 'admin',
      );
      expect(directOk, isTrue);
      expect(authProvider.currentUser, equals(admin));
      verifyNever(mockStaffAuthService.signOut());
    });
  });

  group('AUTH-02 Restoration State, Race Protection, and Role Semantics', () {
    test('exposes restoring state until async restoration completes and notifies listeners', () async {
      final staffCompleter = Completer<UserModel?>();
      final citizenCompleter = Completer<UserModel?>();
      final citizen = UserModel(
        uid: 'cit-restore-01',
        email: '',
        fullName: 'Elena Reyes',
        phoneNumber: '+639171234567',
        role: 'citizen',
        isActive: true,
        createdAt: DateTime(2026, 12, 1),
      );

      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) => staffCompleter.future);
      when(mockCitizenAuthService.restoreSession())
          .thenAnswer((_) => citizenCompleter.future);

      final authProvider = createAuthProvider();
      var notifications = 0;
      authProvider.addListener(() => notifications++);

      expect(authProvider.restorationState, AuthRestorationState.restoring);
      expect(authProvider.isRestoring, isTrue);
      expect(authProvider.isAuthenticated, isFalse);
      expect(authProvider.isCitizen, isFalse);
      expect(authProvider.userRole, isNull);

      staffCompleter.complete(null);
      await Future<void>.delayed(Duration.zero);
      expect(authProvider.isRestoring, isTrue);

      citizenCompleter.complete(citizen);
      await Future<void>.delayed(Duration.zero);

      expect(authProvider.restorationState, AuthRestorationState.ready);
      expect(authProvider.isRestoring, isFalse);
      expect(authProvider.currentUser, equals(citizen));
      expect(authProvider.isCitizen, isTrue);
      expect(authProvider.userRole, 'citizen');
      expect(notifications, greaterThan(0));
    });

    test('transient restoration error notifies listeners, avoids automatic signOut, and recovers via retrySessionRestoration', () async {
      final citizen = UserModel(
        uid: 'cit-retry-01',
        email: '',
        fullName: 'Elena Reyes',
        phoneNumber: '+639171234567',
        role: 'citizen',
        isActive: true,
        createdAt: DateTime(2026, 12, 1),
      );

      var attempt = 0;
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) async => null);
      when(mockCitizenAuthService.restoreSession()).thenAnswer((_) async {
        attempt++;
        if (attempt == 1) {
          throw FirebaseAuthException(code: 'network-request-failed');
        }
        return citizen;
      });

      final authProvider = createAuthProvider();
      var notifications = 0;
      authProvider.addListener(() => notifications++);
      await Future<void>.delayed(Duration.zero);

      expect(authProvider.restorationState, AuthRestorationState.transientError);
      expect(authProvider.hasTransientRestorationError, isTrue);
      expect(authProvider.isRestoring, isFalse);
      expect(authProvider.currentUser, isNull);
      expect(notifications, greaterThan(0));
      verifyNever(mockStaffAuthService.signOut());
      verifyNever(mockCitizenAuthService.signOut());

      await authProvider.retrySessionRestoration();

      expect(authProvider.restorationState, AuthRestorationState.ready);
      expect(authProvider.hasTransientRestorationError, isFalse);
      expect(authProvider.currentUser, equals(citizen));
      expect(testAuthService.currentUser, equals(citizen));
    });

    test('explicit logout from transient restoration error signs out and clears error state', () async {
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
      when(mockCitizenAuthService.restoreSession())
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
      when(mockStaffAuthService.signOut()).thenAnswer((_) async {});
      when(mockCitizenAuthService.signOut()).thenAnswer((_) async {});

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      expect(authProvider.hasTransientRestorationError, isTrue);
      verifyNever(mockStaffAuthService.signOut());

      await authProvider.logout();

      expect(authProvider.restorationState, AuthRestorationState.ready);
      expect(authProvider.hasTransientRestorationError, isFalse);
      expect(authProvider.currentUser, isNull);
      expect(authProvider.errorMessage, isNull);
      verify(mockStaffAuthService.signOut()).called(1);
      verify(mockCitizenAuthService.signOut()).called(1);
    });

    test('older in-flight restoration cannot overwrite a newer successful staff login and loginStaffRbac syncs AuthService', () async {
      final staleStaffRestore = Completer<UserModel?>();
      final dispatcher = UserModel(
        uid: 'disp-race-01',
        email: 'disp@iloilo.gov.ph',
        fullName: 'Dispatcher Race',
        role: 'dispatcher',
        isActive: true,
        createdAt: DateTime(2026, 12, 1),
      );

      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) => staleStaffRestore.future);
      when(mockCitizenAuthService.restoreSession())
          .thenAnswer((_) async => null);
      when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
          .thenAnswer((_) async => dispatcher);

      final authProvider = createAuthProvider();
      expect(authProvider.isRestoring, isTrue);

      final loggedIn = await authProvider.loginStaffRbac(
        emailOrBadge: 'disp@iloilo.gov.ph',
        password: 'password123',
        agency: '',
        role: 'staff',
      );
      expect(loggedIn, isTrue);
      expect(authProvider.currentUser, equals(dispatcher));
      expect(testAuthService.currentUser, equals(dispatcher));
      expect(authProvider.restorationState, AuthRestorationState.ready);

      staleStaffRestore.complete(null);
      await Future<void>.delayed(Duration.zero);

      expect(authProvider.currentUser, equals(dispatcher));
      expect(testAuthService.currentUser, equals(dispatcher));
    });

    test('older in-flight restoration cannot resurrect a session after explicit logout', () async {
      final staleStaffRestore = Completer<UserModel?>();
      final dispatcher = UserModel(
        uid: 'disp-logout-race',
        email: 'disp@iloilo.gov.ph',
        fullName: 'Dispatcher Logout',
        role: 'dispatcher',
        isActive: true,
        createdAt: DateTime(2026, 12, 1),
      );

      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) => staleStaffRestore.future);
      when(mockStaffAuthService.signOut()).thenAnswer((_) async {});
      when(mockCitizenAuthService.signOut()).thenAnswer((_) async {});

      final authProvider = createAuthProvider();
      expect(authProvider.isRestoring, isTrue);

      await authProvider.logout();
      expect(authProvider.currentUser, isNull);
      expect(authProvider.restorationState, AuthRestorationState.ready);

      staleStaffRestore.complete(dispatcher);
      await Future<void>.delayed(Duration.zero);

      expect(authProvider.currentUser, isNull);
      expect(testAuthService.currentUser, isNull);
    });

    test('failed staff login without signOut does not blindly clear a pre-existing AuthService user', () async {
      final existingCitizen = UserModel(
        uid: 'cit-existing-01',
        email: '',
        fullName: 'Existing Citizen',
        phoneNumber: '+639171234567',
        role: 'citizen',
        isActive: true,
        createdAt: DateTime(2026, 12, 1),
      );

      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) async => null);
      when(mockCitizenAuthService.restoreSession())
          .thenAnswer((_) async => existingCitizen);
      when(mockStaffAuthService.signIn(email: anyNamed('email'), password: anyNamed('password')))
          .thenThrow(FirebaseAuthException(code: 'wrong-password'));

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);
      expect(authProvider.currentUser, equals(existingCitizen));
      expect(testAuthService.currentUser, equals(existingCitizen));

      final ok = await authProvider.loginStaffRbac(
        emailOrBadge: 'disp@iloilo.gov.ph',
        password: 'wrong',
        agency: '',
        role: 'staff',
      );
      expect(ok, isFalse);
      expect(authProvider.currentUser, equals(existingCitizen));
      expect(testAuthService.currentUser, equals(existingCitizen));
    });

    test('unauthenticated AuthProvider grants no role and isCitizen is false', () {
      final authProvider = AuthProvider(AuthService(useDemoSession: false));
      expect(authProvider.currentUser, isNull);
      expect(authProvider.isAuthenticated, isFalse);
      expect(authProvider.userRole, isNull);
      expect(authProvider.isCitizen, isFalse);
      expect(authProvider.isDispatcher, isFalse);
      expect(authProvider.isAgency, isFalse);
      expect(authProvider.isAdmin, isFalse);
      expect(authProvider.restorationState, AuthRestorationState.ready);
    });
  });

  group('AUTH-03 Terminal Errors, UID-Aware Cleanup, Resilient Logout, and Rate Limiting', () {
    for (final terminalCode in [
      'user-disabled',
      'user-token-expired',
      'user-not-found',
      'invalid-user-token',
      'agency-claim-required',
      'staff-role-not-authorized',
    ]) {
      test('terminal staff restoration error ($terminalCode) signs out expected UID and blocks citizen fallback', () async {
        when(mockStaffAuthService.currentUid).thenReturn('term-uid-$terminalCode');
        when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
            .thenThrow(FirebaseAuthException(code: terminalCode));
        when(
          mockStaffAuthService.signOut(expectedUid: anyNamed('expectedUid')),
        ).thenAnswer((_) async {});

        final authProvider = createAuthProvider();
        await Future<void>.delayed(Duration.zero);

        verify(
          mockStaffAuthService.signOut(expectedUid: 'term-uid-$terminalCode'),
        ).called(1);
        verifyNever(mockCitizenAuthService.restoreSession());
        expect(authProvider.restorationState, AuthRestorationState.ready);
        expect(authProvider.hasTransientRestorationError, isFalse);
        expect(authProvider.currentUser, isNull);
        expect(authProvider.errorMessage, isNotNull);
      });
    }

    for (final terminalCode in [
      'user-disabled',
      'user-token-expired',
      'user-not-found',
    ]) {
      test('terminal citizen restoration error ($terminalCode) signs out expected UID and settles ready', () async {
        when(mockStaffAuthService.currentUid).thenReturn('cit-term-$terminalCode');
        when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
            .thenAnswer((_) async => null);
        when(mockCitizenAuthService.restoreSession())
            .thenThrow(FirebaseAuthException(code: terminalCode));
        when(
          mockCitizenAuthService.signOut(expectedUid: anyNamed('expectedUid')),
        ).thenAnswer((_) async {});

        final authProvider = createAuthProvider();
        await Future<void>.delayed(Duration.zero);

        verify(
          mockCitizenAuthService.signOut(expectedUid: 'cit-term-$terminalCode'),
        ).called(1);
        expect(authProvider.restorationState, AuthRestorationState.ready);
        expect(authProvider.hasTransientRestorationError, isFalse);
        expect(authProvider.currentUser, isNull);
        expect(authProvider.errorMessage, isNotNull);
      });
    }

    test('superseded citizen login uses UID-aware cleanup and preserves newer staff session and loading state', () async {
      final staleCitizenCompleter = Completer<UserModel>();
      final staleCitizen = UserModel(
        uid: 'cit-stale-01',
        email: '',
        fullName: 'Stale Citizen',
        phoneNumber: '+639171234567',
        role: 'citizen',
        isActive: true,
        createdAt: DateTime(2026, 12, 1),
      );
      final newerDispatcher = UserModel(
        uid: 'disp-newer-01',
        email: 'disp@iloilo.gov.ph',
        fullName: 'Newer Dispatcher',
        role: 'dispatcher',
        isActive: true,
        createdAt: DateTime(2026, 12, 1),
      );

      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) async => null);
      when(mockCitizenAuthService.restoreSession())
          .thenAnswer((_) async => null);
      when(
        mockCitizenAuthService.signInWithPhoneAndPassword(
          rawPhoneNumber: anyNamed('rawPhoneNumber'),
          password: anyNamed('password'),
        ),
      ).thenAnswer((_) => staleCitizenCompleter.future);
      when(
        mockCitizenAuthService.signOut(expectedUid: anyNamed('expectedUid')),
      ).thenAnswer((_) async {});
      when(
        mockStaffAuthService.signIn(
          email: anyNamed('email'),
          password: anyNamed('password'),
        ),
      ).thenAnswer((_) async => newerDispatcher);

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);

      final staleFuture = authProvider.loginCitizenWithPhonePassword(
        phoneNumber: '09171234567',
        password: 'Password123!',
      );
      expect(authProvider.isLoading, isTrue);

      final staffOk = await authProvider.loginStaffRbac(
        emailOrBadge: 'disp@iloilo.gov.ph',
        password: 'Password123!',
        agency: '',
        role: 'staff',
      );
      expect(staffOk, isTrue);
      expect(authProvider.currentUser, equals(newerDispatcher));

      staleCitizenCompleter.complete(staleCitizen);
      final staleOk = await staleFuture;

      expect(staleOk, isFalse);
      verify(
        mockCitizenAuthService.signOut(expectedUid: staleCitizen.uid),
      ).called(1);
      verifyNever(
        mockStaffAuthService.signOut(expectedUid: anyNamed('expectedUid')),
      );
      expect(authProvider.currentUser, equals(newerDispatcher));
      expect(testAuthService.currentUser, equals(newerDispatcher));
      expect(authProvider.errorMessage, isNull);
      expect(authProvider.isLoading, isFalse);
    });

    test('post-auth staff rejection while signed in reconciles cleared Firebase session', () async {
      final existingCitizen = UserModel(
        uid: 'cit-existing-02',
        email: '',
        fullName: 'Existing Citizen',
        phoneNumber: '+639171234567',
        role: 'citizen',
        isActive: true,
        createdAt: DateTime(2026, 12, 1),
      );

      when(mockStaffAuthService.currentUid).thenReturn(existingCitizen.uid);
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) async => null);
      when(mockCitizenAuthService.restoreSession())
          .thenAnswer((_) async => existingCitizen);
      when(
        mockStaffAuthService.signIn(
          email: anyNamed('email'),
          password: anyNamed('password'),
        ),
      ).thenAnswer((_) async {
        when(mockStaffAuthService.currentUid).thenReturn(null);
        throw FirebaseAuthException(code: 'staff-role-not-authorized');
      });

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);
      expect(authProvider.currentUser, equals(existingCitizen));

      final ok = await authProvider.loginStaffRbac(
        emailOrBadge: 'citizen-as-staff@iloilo.gov.ph',
        password: 'Password123!',
        agency: '',
        role: 'staff',
      );

      expect(ok, isFalse);
      expect(authProvider.currentUser, isNull);
      expect(testAuthService.currentUser, isNull);
    });

    test('failed login during restoring preserves transientError when Firebase session still exists', () async {
      final pendingRestore = Completer<UserModel?>();
      when(mockStaffAuthService.currentUid).thenReturn('persisted-uid-1');
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) => pendingRestore.future);
      when(
        mockStaffAuthService.signIn(
          email: anyNamed('email'),
          password: anyNamed('password'),
        ),
      ).thenThrow(FirebaseAuthException(code: 'wrong-password'));

      final authProvider = createAuthProvider();
      expect(authProvider.isRestoring, isTrue);

      final ok = await authProvider.loginStaffRbac(
        emailOrBadge: 'disp@iloilo.gov.ph',
        password: 'wrong',
        agency: '',
        role: 'staff',
      );

      expect(ok, isFalse);
      expect(authProvider.restorationState, AuthRestorationState.transientError);
      expect(authProvider.hasTransientRestorationError, isTrue);
    });

    test('logout clears local state even when a secondary signOut throws, and avoids stuck restoring on total failure', () async {
      final dispatcher = UserModel(
        uid: 'disp-partial-logout',
        email: 'disp@iloilo.gov.ph',
        fullName: 'Dispatcher',
        role: 'dispatcher',
        isActive: true,
        createdAt: DateTime(2026, 12, 1),
      );
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) async => dispatcher);
      when(mockStaffAuthService.signOut()).thenAnswer((_) async {});
      when(mockCitizenAuthService.signOut())
          .thenThrow(StateError('Secondary cleanup error'));

      final authProvider = createAuthProvider();
      await Future<void>.delayed(Duration.zero);
      expect(authProvider.currentUser, equals(dispatcher));

      await expectLater(authProvider.logout(), throwsA(isA<StateError>()));
      expect(authProvider.currentUser, isNull);
      expect(testAuthService.currentUser, isNull);
      expect(authProvider.restorationState, AuthRestorationState.ready);

      final pendingRestore = Completer<UserModel?>();
      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) => pendingRestore.future);
      when(mockStaffAuthService.signOut())
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
      when(mockCitizenAuthService.signOut())
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));

      final restoringProvider = createAuthProvider();
      expect(restoringProvider.isRestoring, isTrue);

      await expectLater(
        restoringProvider.logout(),
        throwsA(isA<FirebaseAuthException>()),
      );
      expect(restoringProvider.isRestoring, isFalse);
      expect(restoringProvider.hasTransientRestorationError, isTrue);
    });

    test('DISP-01 staff rate limiter enforces pre-call cooldown, case-insensitive keys, bounded backoff, success reset, concurrency guard, and stale eviction', () async {
      var now = DateTime(2026, 12, 7, 12, 0, 0);
      final dispatcher = UserModel(
        uid: 'disp-rl-01',
        email: 'dispatcher@iloilo.gov.ph',
        fullName: 'Dispatcher RL',
        role: 'dispatcher',
        isActive: true,
        createdAt: now,
      );

      when(mockStaffAuthService.restoreSession(forceRefresh: anyNamed('forceRefresh')))
          .thenAnswer((_) async => null);
      when(mockCitizenAuthService.restoreSession())
          .thenAnswer((_) async => null);

      var signInCalls = 0;
      var shouldSucceed = false;
      when(
        mockStaffAuthService.signIn(
          email: anyNamed('email'),
          password: anyNamed('password'),
        ),
      ).thenAnswer((_) async {
        signInCalls++;
        if (shouldSucceed) return dispatcher;
        throw FirebaseAuthException(code: 'wrong-password');
      });

      final authProvider = AuthProvider(
        testAuthService,
        firebaseCitizenAuthService: mockCitizenAuthService,
        firebaseStaffAuthService: mockStaffAuthService,
        clock: () => now,
      );
      await Future<void>.delayed(Duration.zero);

      final emailVariants = [
        'Dispatcher@Iloilo.gov.ph',
        'dispatcher@iloilo.gov.ph',
        '  DISPATCHER@iloilo.gov.ph  ',
        'dispatcher@ILOILO.gov.ph',
        'Dispatcher@iloilo.gov.ph ',
      ];
      for (final variant in emailVariants) {
        final ok = await authProvider.loginStaffRbac(
          emailOrBadge: variant,
          password: 'wrong',
          agency: '',
          role: 'staff',
        );
        expect(ok, isFalse);
      }
      expect(signInCalls, 5);
      expect(authProvider.errorMessage, contains('30 seconds'));

      now = now.add(const Duration(seconds: 5));
      final blockedOk = await authProvider.loginStaffRbac(
        emailOrBadge: 'DISPATCHER@ILOILO.GOV.PH',
        password: 'correct-password',
        agency: '',
        role: 'staff',
      );
      expect(blockedOk, isFalse);
      expect(signInCalls, 5);
      expect(authProvider.errorMessage, contains('25 seconds'));

      final expectedCooldowns = [60, 120, 240, 300, 300, 300];
      var waitSeconds = 30;
      for (final expected in expectedCooldowns) {
        now = now.add(Duration(seconds: waitSeconds));
        final ok = await authProvider.loginStaffRbac(
          emailOrBadge: 'dispatcher@iloilo.gov.ph',
          password: 'wrong',
          agency: '',
          role: 'staff',
        );
        expect(ok, isFalse);
        expect(authProvider.errorMessage, contains('$expected seconds'));
        waitSeconds = expected;
      }

      now = now.add(const Duration(seconds: 301));
      shouldSucceed = true;
      final recovered = await authProvider.loginStaffRbac(
        emailOrBadge: 'Dispatcher@Iloilo.gov.ph',
        password: 'CorrectPassword!',
        agency: '',
        role: 'staff',
      );
      expect(recovered, isTrue);
      expect(
        authProvider.staffLoginRateLimiter.remainingCooldownSeconds(
          'dispatcher@iloilo.gov.ph',
        ),
        0,
      );

      final inflightCompleter = Completer<UserModel>();
      when(
        mockStaffAuthService.signIn(
          email: anyNamed('email'),
          password: anyNamed('password'),
        ),
      ).thenAnswer((_) {
        signInCalls++;
        return inflightCompleter.future;
      });
      final callsBeforeConcurrent = signInCalls;
      final firstAttempt = authProvider.loginStaffRbac(
        emailOrBadge: 'other@iloilo.gov.ph',
        password: 'pw',
        agency: '',
        role: 'staff',
      );
      final concurrentAttempt = await authProvider.loginStaffRbac(
        emailOrBadge: 'other@iloilo.gov.ph',
        password: 'pw',
        agency: '',
        role: 'staff',
      );
      expect(concurrentAttempt, isFalse);
      expect(signInCalls, callsBeforeConcurrent + 1);
      inflightCompleter.complete(dispatcher);
      expect(await firstAttempt, isTrue);

      for (var i = 0; i < 120; i++) {
        authProvider.staffLoginRateLimiter.recordFailure('spray$i@iloilo.gov.ph');
        now = now.add(const Duration(milliseconds: 10));
      }
      expect(
        authProvider.staffLoginRateLimiter.trackedIdentifierCount,
        lessThanOrEqualTo(100),
      );

      now = now.add(const Duration(minutes: 31));
      expect(
        authProvider.staffLoginRateLimiter.remainingCooldownSeconds(
          'spray119@iloilo.gov.ph',
        ),
        0,
      );
      expect(authProvider.staffLoginRateLimiter.trackedIdentifierCount, 0);
    });
  });
}

class TestAuthService extends AuthService {
  UserModel? _currentUser;
  final StreamController<UserModel?> _controller = StreamController<UserModel?>.broadcast();

  @override
  UserModel? get currentUser => _currentUser;

  @override
  Stream<UserModel?> get authStateChanges => _controller.stream;

  @override
  void setCurrentUser(UserModel? user) {
    _currentUser = user;
    _controller.add(user);
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
    _controller.add(null);
  }
}