import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/config/theme.dart';
import 'package:sugid/models/incident_model.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/screens/citizen/profile_screen.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/firebase_citizen_auth_service.dart';
import 'package:sugid/services/firebase_incident_repository.dart';
import 'package:sugid/services/incident_service.dart';

class _RecordingCitizenAuthService extends Fake
    implements FirebaseCitizenAuthService {
  _RecordingCitizenAuthService({
    this.onUpdate,
    this.restoreResult,
  });

  final Future<UserModel> Function({
    required UserModel currentUser,
    required String fullName,
    required String barangay,
    String? emergencyContactName,
    String? emergencyContactPhone,
  })? onUpdate;

  final UserModel? restoreResult;
  int updateCallCount = 0;
  Map<String, Object?>? lastUpdateArgs;

  @override
  String? get currentUid => restoreResult?.uid;

  @override
  Future<UserModel?> restoreSession() async => restoreResult;

  @override
  Future<void> signOut({String? expectedUid}) async {}

  @override
  Future<UserModel> updateCitizenProfile({
    required UserModel currentUser,
    required String fullName,
    required String barangay,
    String? emergencyContactName,
    String? emergencyContactPhone,
  }) async {
    updateCallCount++;
    lastUpdateArgs = <String, Object?>{
      'currentUser': currentUser,
      'fullName': fullName,
      'barangay': barangay,
      'emergencyContactName': emergencyContactName,
      'emergencyContactPhone': emergencyContactPhone,
    };
    if (onUpdate != null) {
      return onUpdate!(
        currentUser: currentUser,
        fullName: fullName,
        barangay: barangay,
        emergencyContactName: emergencyContactName,
        emergencyContactPhone: emergencyContactPhone,
      );
    }
    final normalizedName = FirebaseCitizenAuthService.validateProfileFullName(
      fullName,
    );
    final normalizedBarangay =
        FirebaseCitizenAuthService.validateProfileBarangay(barangay);
    final normalizedContactName =
        FirebaseCitizenAuthService.validateOptionalEmergencyContactName(
          emergencyContactName,
        );
    final normalizedContactPhone =
        FirebaseCitizenAuthService.validateAndNormalizeEmergencyContactPhone(
          emergencyContactPhone,
        );
    return currentUser.copyWith(
      fullName: normalizedName,
      barangay: normalizedBarangay,
      emergencyContactName: normalizedContactName,
      emergencyContactPhone: normalizedContactPhone,
    );
  }
}

class _FakeProfileIncidentRepository extends Fake
    implements FirebaseIncidentRepository {
  _FakeProfileIncidentRepository(this._initialIncidents);

  final List<IncidentModel> _initialIncidents;
  final StreamController<List<IncidentModel>> controller =
      StreamController<List<IncidentModel>>.broadcast();

  @override
  bool isSignedInAs(UserModel user) => true;

  @override
  Stream<List<IncidentModel>> watchIncidents(UserModel user) async* {
    yield List<IncidentModel>.unmodifiable(_initialIncidents);
    yield* controller.stream;
  }

  Future<void> dispose() => controller.close();
}

UserModel _sampleCitizen({
  String uid = 'cit-profile-1',
  String fullName = 'Maria Santos',
  String barangay = 'Jaro - Plaza Rizal',
  String? phoneNumber = '+639171234567',
  String? emergencyContactName = 'Pedro Santos',
  String? emergencyContactPhone = '(033) 337-3011',
}) => UserModel(
  uid: uid,
  email: '',
  fullName: fullName,
  phoneNumber: phoneNumber,
  role: 'citizen',
  barangay: barangay,
  emergencyContactName: emergencyContactName,
  emergencyContactPhone: emergencyContactPhone,
  isActive: true,
  createdAt: DateTime(2026, 12, 1),
);

void main() {
  group('UI-01C UserModel nullable clearing & AuthProvider.updateCitizenProfile', () {
    test('UserModel.copyWith clears nullable emergency contact fields to null while preserving omitted fields', () {
      final original = _sampleCitizen();
      final keepEmergency = original.copyWith(fullName: 'Maria Reyes');
      expect(keepEmergency.emergencyContactName, 'Pedro Santos');
      expect(keepEmergency.emergencyContactPhone, '(033) 337-3011');

      final cleared = original.copyWith(
        emergencyContactName: null,
        emergencyContactPhone: null,
      );
      expect(cleared.emergencyContactName, isNull);
      expect(cleared.emergencyContactPhone, isNull);
      expect(cleared.phoneNumber, '+639171234567');
    });

    test('AuthProvider.updateCitizenProfile updates in-memory state, syncs AuthService, and clears optional fields', () async {
      final initialUser = _sampleCitizen();
      final authService = AuthService(useDemoSession: false)
        ..setCurrentUser(initialUser);
      final citizenService = _RecordingCitizenAuthService(
        restoreResult: initialUser,
      );
      final authProvider = AuthProvider(
        authService,
        firebaseCitizenAuthService: citizenService,
      );
      addTearDown(authProvider.dispose);
      await authProvider.restoreSessionForTesting();

      final saved = await authProvider.updateCitizenProfile(
        fullName: '  Maria L. Santos  ',
        barangay: 'City Proper - Calle Real',
        emergencyContactName: '   ',
        emergencyContactPhone: '',
      );

      expect(saved, isTrue);
      expect(authProvider.errorMessage, isNull);
      expect(authProvider.currentUser?.fullName, 'Maria L. Santos');
      expect(authProvider.currentUser?.barangay, 'City Proper - Calle Real');
      expect(authProvider.currentUser?.emergencyContactName, isNull);
      expect(authProvider.currentUser?.emergencyContactPhone, isNull);
      expect(authService.currentUser?.fullName, 'Maria L. Santos');
      expect(authService.currentUser?.emergencyContactName, isNull);
      expect(authService.currentUser?.emergencyContactPhone, isNull);
    });

    test('AuthProvider.updateCitizenProfile preserves user state on persistence failure', () async {
      final initialUser = _sampleCitizen();
      final authService = AuthService(useDemoSession: false)
        ..setCurrentUser(initialUser);
      final citizenService = _RecordingCitizenAuthService(
        restoreResult: initialUser,
        onUpdate: ({
          required currentUser,
          required fullName,
          required barangay,
          emergencyContactName,
          emergencyContactPhone,
        }) async {
          throw StateError('Firestore update failed');
        },
      );
      final authProvider = AuthProvider(
        authService,
        firebaseCitizenAuthService: citizenService,
      );
      addTearDown(authProvider.dispose);
      await authProvider.restoreSessionForTesting();

      final saved = await authProvider.updateCitizenProfile(
        fullName: 'Should Not Persist',
        barangay: 'Molo - Boulevard',
      );

      expect(saved, isFalse);
      expect(authProvider.errorMessage, 'Firestore update failed');
      expect(authProvider.currentUser?.fullName, 'Maria Santos');
      expect(authService.currentUser?.fullName, 'Maria Santos');
    });

    test('AuthProvider.updateCitizenProfile does not restore stale user state after logout', () async {
      final initialUser = _sampleCitizen();
      final authService = AuthService(useDemoSession: false)
        ..setCurrentUser(initialUser);
      final completer = Completer<UserModel>();
      final citizenService = _RecordingCitizenAuthService(
        restoreResult: initialUser,
        onUpdate: ({
          required currentUser,
          required fullName,
          required barangay,
          emergencyContactName,
          emergencyContactPhone,
        }) => completer.future,
      );
      final authProvider = AuthProvider(
        authService,
        firebaseCitizenAuthService: citizenService,
      );
      addTearDown(authProvider.dispose);
      await authProvider.restoreSessionForTesting();

      final saveFuture = authProvider.updateCitizenProfile(
        fullName: 'Stale Name',
        barangay: 'Jaro - Plaza Rizal',
      );
      await Future<void>.delayed(Duration.zero);
      expect(authProvider.isSavingProfile, isTrue);

      await authProvider.logout();
      expect(authProvider.currentUser, isNull);

      completer.complete(initialUser.copyWith(fullName: 'Stale Name'));
      final saved = await saveFuture;

      expect(saved, isFalse);
      expect(authProvider.currentUser, isNull);
      expect(authService.currentUser, isNull);
      expect(authProvider.isSavingProfile, isFalse);
    });

    test('AuthProvider.updateCitizenProfile does not overwrite a replacement account session', () async {
      final userA = _sampleCitizen(uid: 'cit-A', fullName: 'Citizen A');
      final userB = _sampleCitizen(uid: 'cit-B', fullName: 'Citizen B');
      final authService = AuthService(useDemoSession: false)
        ..setCurrentUser(userA);
      final completer = Completer<UserModel>();
      final citizenService = _RecordingCitizenAuthService(
        restoreResult: userA,
        onUpdate: ({
          required currentUser,
          required fullName,
          required barangay,
          emergencyContactName,
          emergencyContactPhone,
        }) => completer.future,
      );
      final authProvider = AuthProvider(
        authService,
        firebaseCitizenAuthService: citizenService,
      );
      addTearDown(authProvider.dispose);
      await authProvider.restoreSessionForTesting();

      final saveFuture = authProvider.updateCitizenProfile(
        fullName: 'Citizen A Updated',
        barangay: 'Jaro - Plaza Rizal',
      );
      await Future<void>.delayed(Duration.zero);

      authService.setCurrentUser(userB);
      await Future<void>.delayed(Duration.zero);
      expect(authProvider.currentUser?.uid, 'cit-B');

      completer.complete(userA.copyWith(fullName: 'Citizen A Updated'));
      final saved = await saveFuture;

      expect(saved, isFalse);
      expect(authProvider.currentUser?.uid, 'cit-B');
      expect(authProvider.currentUser?.fullName, 'Citizen B');
      expect(authService.currentUser?.uid, 'cit-B');
    });
  });

  group('UI-01C ProfileScreen Widget Editing & Preservation', () {
    testWidgets(
      'hydrates fields, supports legacy barangay without assertion, displays read-only verified phone in both locations, and saves valid edits including Iloilo landline',
      (tester) async {
        tester.view.physicalSize = const Size(430, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = _sampleCitizen(
          barangay: 'Jaro - Democracia',
          emergencyContactName: 'Elena Santos',
          emergencyContactPhone: '(033) 337-3011',
        );
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final citizenService = _RecordingCitizenAuthService(
          restoreResult: citizen,
        );
        final authProvider = AuthProvider(
          authService,
          firebaseCitizenAuthService: citizenService,
        );
        final incident = IncidentModel(
          id: 'INC-PROF-1',
          reporterId: citizen.uid,
          reporterName: citizen.fullName,
          reporterPhone: citizen.phoneNumber ?? '',
          category: 'Fire',
          description: 'Smoke near market stall.',
          latitude: 10.7202,
          longitude: 122.5621,
          barangay: 'Jaro - Plaza Rizal',
          status: AppConstants.statusPending,
          priority: AppConstants.priorityHigh,
          createdAt: DateTime(2026, 12, 6, 10, 0),
          updatedAt: DateTime(2026, 12, 6, 10, 5),
        );
        final repo = _FakeProfileIncidentRepository([incident]);
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        )..setAuthenticatedUser(citizen);

        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(repo.dispose);
        await authProvider.restoreSessionForTesting();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ProfileScreen(),
                      ),
                    ),
                    child: const Text('Open Profile'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Profile'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Profile & Emergency Contact'), findsOneWidget);
        expect(find.text('My Incident Submissions'), findsOneWidget);
        expect(find.text('Smoke near market stall.'), findsOneWidget);

        expect(find.text('+639171234567'), findsNWidgets(2));
        final verifiedPhoneField = tester.widget<TextFormField>(
          find.byKey(const Key('profile-verified-phone-field')),
        );
        expect(verifiedPhoneField.enabled, isFalse);

        expect(find.text('Elena Santos'), findsOneWidget);
        expect(find.text('(033) 337-3011'), findsOneWidget);
        expect(find.text('Jaro - Democracia'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('profile-full-name-field')),
          'Maria Clara Santos',
        );
        await tester.tap(find.byKey(const Key('profile-barangay-field')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('City Proper - Calle Real').last);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('profile-emergency-name-field')),
          'Jose Santos',
        );
        await tester.enterText(
          find.byKey(const Key('profile-emergency-phone-field')),
          '(033) 333-1111',
        );

        repo.controller.add([incident]);
        await tester.pump();
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('profile-full-name-field')),
              )
              .controller
              ?.text,
          'Maria Clara Santos',
        );

        final saveButton = find.byKey(const Key('profile-save-button'));
        await tester.ensureVisible(saveButton);
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        expect(citizenService.updateCallCount, 1);
        expect(find.text('Profile updated successfully.'), findsOneWidget);
        expect(authProvider.currentUser?.fullName, 'Maria Clara Santos');
        expect(
          authProvider.currentUser?.barangay,
          'City Proper - Calle Real',
        );
        expect(authProvider.currentUser?.emergencyContactName, 'Jose Santos');
        expect(
          authProvider.currentUser?.emergencyContactPhone,
          '(033) 333-1111',
        );
        expect(
          find.text('REGISTERED RESIDENT: City Proper - Calle Real'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.byKey(const Key('profile-back-button')));
        await tester.tap(find.byKey(const Key('profile-back-button')));
        await tester.pumpAndSettle();
        expect(find.text('Open Profile'), findsOneWidget);
      },
    );

    testWidgets(
      'validates invalid inputs, prevents duplicate submissions while saving, and shows inline error on failure',
      (tester) async {
        tester.view.physicalSize = const Size(430, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final citizen = _sampleCitizen();
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(citizen);
        final saveCompleter = Completer<UserModel>();
        final citizenService = _RecordingCitizenAuthService(
          restoreResult: citizen,
          onUpdate: ({
            required currentUser,
            required fullName,
            required barangay,
            emergencyContactName,
            emergencyContactPhone,
          }) => saveCompleter.future,
        );
        final authProvider = AuthProvider(
          authService,
          firebaseCitizenAuthService: citizenService,
        );
        final incidentProvider = IncidentProvider(IncidentService());
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        await authProvider.restoreSessionForTesting();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const ProfileScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('profile-full-name-field')),
          '   ',
        );
        await tester.enterText(
          find.byKey(const Key('profile-emergency-phone-field')),
          'not-a-phone',
        );
        final saveButton = find.byKey(const Key('profile-save-button'));
        await tester.ensureVisible(saveButton);
        await tester.tap(saveButton);
        await tester.pump();

        expect(find.text('Full name cannot be empty.'), findsOneWidget);
        expect(
          find.textContaining('Enter a valid Philippine mobile number'),
          findsOneWidget,
        );
        expect(citizenService.updateCallCount, 0);

        await tester.enterText(
          find.byKey(const Key('profile-full-name-field')),
          'Maria Santos Updated',
        );
        await tester.enterText(
          find.byKey(const Key('profile-emergency-phone-field')),
          '0918 555 0199',
        );
        await tester.tap(saveButton);
        await tester.pump();

        expect(find.text('Saving...'), findsOneWidget);
        expect(
          tester.widget<FilledButton>(saveButton).onPressed,
          isNull,
        );
        await tester.tap(saveButton, warnIfMissed: false);
        await tester.pump();
        expect(citizenService.updateCallCount, 1);

        saveCompleter.completeError(StateError('Network unavailable'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('profile-save-error')), findsOneWidget);
        expect(find.text('Network unavailable'), findsOneWidget);
        expect(find.text('Save Changes'), findsOneWidget);
        expect(authProvider.currentUser?.fullName, 'Maria Santos');
      },
    );
  });
}
