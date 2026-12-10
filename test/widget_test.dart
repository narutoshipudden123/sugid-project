import 'package:flutter_test/flutter_test.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/models/incident_model.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/incident_service.dart';
import 'package:sugid/services/phone_number_utils.dart';

final _testCitizen = UserModel(
  uid: 'test-citizen',
  email: 'citizen@example.test',
  fullName: 'Test Citizen',
  phoneNumber: '+639171234567',
  role: 'citizen',
  createdAt: DateTime(2026, 1, 1),
);

void main() {
  group('SUGID Domain & Priority Unit Tests', () {
    test('IncidentModel calculates High priority for Fire category', () {
      final priority = IncidentModel.calculatePriority('Fire');
      expect(priority, AppConstants.priorityHigh);
    });

    test('IncidentModel calculates High priority for severe Flood', () {
      final priority = IncidentModel.calculatePriority('Flood', isSevere: true);
      expect(priority, AppConstants.priorityHigh);
    });

    test('IncidentModel calculates Standard priority for minor hazards', () {
      final priority = IncidentModel.calculatePriority(
        'Hazard',
        isSevere: false,
      );
      expect(priority, AppConstants.priorityStandard);
    });

    test('IncidentModel does not treat missing coordinates as a location', () {
      final incident = IncidentModel.fromMap({
        'id': 'INC-UNKNOWN',
        'category': 'Hazard',
      });

      expect(incident.hasValidLocation, isFalse);
      expect(incident.locationIsKnown, isFalse);
    });

    test('IncidentModel keeps local sync state out of Firestore data', () {
      final incident = IncidentModel.fromMap({
        'id': 'INC-PENDING-SYNC',
        'isServerConfirmed': false,
      });

      expect(incident.isServerConfirmed, isFalse);
      expect(incident.toMap().containsKey('isServerConfirmed'), isFalse);
    });

    test(
      'IncidentModel preserves a reported location through serialization',
      () {
        final incident = IncidentModel.fromMap({
          'id': 'INC-LOCATED',
          'latitude': 10.7,
          'longitude': 122.5,
        });

        expect(incident.hasValidLocation, isTrue);
        expect(
          IncidentModel.fromMap(incident.toMap()).hasValidLocation,
          isTrue,
        );
      },
    );

    test('UserModel role validation and serialization', () {
      final citizen = UserModel(
        uid: 'user_123',
        email: 'maria@iloilo.ph',
        fullName: 'Maria Santos',
        role: 'citizen',
        barangay: 'Mandurriao - Diversion Road',
        createdAt: DateTime.now(),
      );

      expect(citizen.isCitizen, isTrue);
      expect(citizen.isDispatcher, isFalse);
      expect(citizen.isAdmin, isFalse);

      final map = citizen.toMap();
      final reconstituted = UserModel.fromMap(map);
      expect(reconstituted.fullName, 'Maria Santos');
      expect(reconstituted.role, 'citizen');
    });

    test('IncidentService seeds and updates incident lifecycle', () async {
      final service = IncidentService();
      expect(service.allIncidents.length, greaterThanOrEqualTo(5));

      final first = service.allIncidents.first;
      await service.verifyIncident(
        incidentId: first.id,
        priority: AppConstants.priorityHigh,
        dispatcherName: 'Officer Dan Ramirez',
      );

      final updated = service.allIncidents.firstWhere((e) => e.id == first.id);
      expect(updated.status, AppConstants.statusVerified);
      expect(updated.statusHistory.last.changedByName, 'Officer Dan Ramirez');
    });

    test(
      'Unauthenticated incident submission is not described as dispatched',
      () async {
        final provider = IncidentProvider(IncidentService());

        final report = await provider.submitIncident(
          reporterId: _testCitizen.uid,
          reporterName: _testCitizen.fullName,
          reporterPhone: _testCitizen.phoneNumber ?? '',
          category: 'Hazard',
          description: 'A fallen branch is blocking the residential road.',
          barangay: 'Mandurriao',
          latitude: 10.7,
          longitude: 122.5,
          photoUrl: 'https://example.com/demo-photo.jpg',
        );

        expect(report, isNull);
        expect(
          provider.errorMessage,
          contains('Firebase authentication is required'),
        );
      },
    );
  });

  group('SUGID Authentication State Tests', () {
    test('AuthService starts signed out and accepts a current user', () {
      final authService = AuthService();

      expect(authService.currentUser, isNull);
      authService.setCurrentUser(_testCitizen);

      expect(authService.currentUser, same(_testCitizen));
      expect(authService.currentUser?.isCitizen, isTrue);
    });

    test('AuthService publishes current-user changes and signs out', () async {
      final authService = AuthService();
      final states = <UserModel?>[];
      final subscription = authService.authStateChanges.listen(states.add);

      authService.setCurrentUser(_testCitizen);
      await authService.signOut();
      await Future<void>.delayed(Duration.zero);

      expect(states, contains(_testCitizen));
      expect(states.last, isNull);
      expect(authService.currentUser, isNull);
      await subscription.cancel();
    });

    test('Phone number normalization supports Firebase phone auth input', () {
      expect(
        PhoneNumberUtils.normalizePhMobile('0917 123 4567'),
        '+639171234567',
      );
      expect(PhoneNumberUtils.normalizePhMobile('not a phone'), isNull);
    });
  });

  group('Incident submission photo validation', () {
    test('fails without photo URL via provider', () async {
      final provider = IncidentProvider(IncidentService());
      final result = await provider.submitIncident(
        reporterId: 'test_1',
        reporterName: 'Test User',
        reporterPhone: '+63 900 000 0000',
        category: 'Hazard',
        description: 'A tree is blocking the residential road.',
        barangay: 'Mandurriao',
        latitude: 10.7,
        longitude: 122.5,
        photoUrl: '',
      );
      expect(result, isNull);
      expect(
        provider.errorMessage,
        contains('Photo evidence is required before submitting an incident'),
      );
    });

    test('fails with whitespace-only photo URL via provider', () async {
      final provider = IncidentProvider(IncidentService());
      final result = await provider.submitIncident(
        reporterId: 'test_1',
        reporterName: 'Test User',
        reporterPhone: '+63 900 000 0000',
        category: 'Hazard',
        description: 'A tree is blocking the residential road.',
        barangay: 'Mandurriao',
        latitude: 10.7,
        longitude: 122.5,
        photoUrl: '   ',
      );
      expect(result, isNull);
      expect(
        provider.errorMessage,
        contains('Photo evidence is required before submitting an incident'),
      );
    });

    test(
      'requires Firebase authentication even with a valid photo URL',
      () async {
        final provider = IncidentProvider(IncidentService());
        final result = await provider.submitIncident(
          reporterId: 'test_1',
          reporterName: 'Test User',
          reporterPhone: '+63 900 000 0000',
          category: 'Hazard',
          description: 'A tree is blocking the residential road.',
          barangay: 'Mandurriao',
          latitude: 10.7,
          longitude: 122.5,
          photoUrl: 'https://example.com/valid-photo.jpg',
        );
        expect(result, isNull);
        expect(
          provider.errorMessage,
          contains('Firebase authentication is required'),
        );
      },
    );
  });

  group('Firestore rules photo URL enforcement (requires Firebase backend)', () {

  });

  group('SUGID Current Authentication Contract Tests', () {});

  group('UserModel Role Behavior', () {
    test('UserModel correctly distinguishes citizen from staff roles', () {
      final citizen = UserModel(
        uid: 'citizen-001',
        email: 'citizen@test.com',
        fullName: 'Test Citizen',
        role: 'citizen',
        isActive: true,
        createdAt: DateTime.now(),
      );

      final dispatcher = UserModel(
        uid: 'disp-001',
        email: 'disp@test.com',
        fullName: 'Test Dispatcher',
        role: 'dispatcher',
        isActive: true,
        createdAt: DateTime.now(),
      );

      final admin = UserModel(
        uid: 'admin-001',
        email: 'admin@test.com',
        fullName: 'Test Admin',
        role: 'admin',
        isActive: true,
        createdAt: DateTime.now(),
      );

      final agency = UserModel(
        uid: 'agency-001',
        email: 'agency@test.com',
        fullName: 'ICER',
        role: 'agency',
        department: 'ICER',
        isActive: true,
        createdAt: DateTime.now(),
      );

      expect(citizen.isCitizen, isTrue);
      expect(citizen.isDispatcher, isFalse);
      expect(citizen.isAdmin, isFalse);
      expect(citizen.isAgency, isFalse);

      expect(dispatcher.isCitizen, isFalse);
      expect(dispatcher.isDispatcher, isTrue);
      expect(dispatcher.isAdmin, isFalse);
      expect(dispatcher.isAgency, isFalse);

      expect(admin.isCitizen, isFalse);
      expect(admin.isDispatcher, isTrue);
      expect(admin.isAdmin, isTrue);
      expect(admin.isAgency, isFalse);

      expect(agency.isCitizen, isFalse);
      expect(agency.isDispatcher, isFalse);
      expect(agency.isAdmin, isFalse);
      expect(agency.isAgency, isTrue);
    });

    test('Agency validation accepts canonical agencies and rejects legacy short codes', () {
      final canonicalIcer = UserModel(
        uid: 'agency-icer',
        email: 'icer@test.com',
        fullName: 'Iloilo City Emergency Response (ICER)',
        role: 'agency',
        department: 'Iloilo City Emergency Response (ICER)',
        isActive: true,
        createdAt: DateTime.now(),
      );

      final canonicalBfp = UserModel(
        uid: 'agency-bfp',
        email: 'bfp@test.com',
        fullName: 'Bureau of Fire Protection (BFP Iloilo)',
        role: 'agency',
        department: 'Bureau of Fire Protection (BFP Iloilo)',
        isActive: true,
        createdAt: DateTime.now(),
      );

      final legacyShortCode = UserModel(
        uid: 'agency-legacy',
        email: 'legacy@test.com',
        fullName: 'Legacy ICER',
        role: 'agency',
        department: 'ICER',
        isActive: true,
        createdAt: DateTime.now(),
      );

      expect(
        canonicalIcer.isAgency &&
            AppConstants.isCanonicalAgency(canonicalIcer.department),
        isTrue,
      );
      expect(
        canonicalBfp.isAgency &&
            AppConstants.isCanonicalAgency(canonicalBfp.department),
        isTrue,
      );
      expect(
        legacyShortCode.isAgency &&
            AppConstants.isCanonicalAgency(legacyShortCode.department),
        isFalse,
      );
    });
  });

  group('AuthService Basic Behavior', () {
    late AuthService authService;

    setUp(() {
      authService = AuthService();
    });

    tearDown(() async {
      await authService.signOut();
    });

    test('AuthService starts signed out and accepts a current user', () {
      final citizen = UserModel(
        uid: 'test-citizen',
        email: 'citizen@test.com',
        fullName: 'Test Citizen',
        role: 'citizen',
        isActive: true,
        createdAt: DateTime.now(),
      );

      expect(authService.currentUser, isNull);
      authService.setCurrentUser(citizen);

      expect(authService.currentUser, same(citizen));
      expect(authService.currentUser?.isCitizen, isTrue);
    });

    test('AuthService publishes current-user changes and signs out', () async {
      final citizen = UserModel(
        uid: 'test-citizen',
        email: 'citizen@test.com',
        fullName: 'Test Citizen',
        role: 'citizen',
        isActive: true,
        createdAt: DateTime.now(),
      );

      final states = <UserModel?>[];
      final subscription = authService.authStateChanges.listen(states.add);

      authService.setCurrentUser(citizen);
      await authService.signOut();
      await Future<void>.delayed(Duration.zero);

      expect(states, contains(citizen));
      expect(states.last, isNull);
      expect(authService.currentUser, isNull);
      await subscription.cancel();
    });
  });
}
