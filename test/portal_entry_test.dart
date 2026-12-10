import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sugid/config/constants.dart';
import 'package:sugid/main.dart';
import 'package:sugid/models/incident_model.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/screens/admin/admin_dashboard.dart';
import 'package:sugid/screens/agency/agency_dashboard.dart';
import 'package:sugid/screens/auth/citizen_account_screen.dart';
import 'package:sugid/screens/auth/citizen_entry_screen.dart';
import 'package:sugid/screens/auth/login_screen.dart';
import 'package:sugid/screens/citizen/emergency_resources_screen.dart';
import 'package:sugid/screens/citizen/incident_detail_screen.dart';
import 'package:sugid/screens/citizen/profile_screen.dart';
import 'package:sugid/screens/dispatcher/dispatcher_dashboard.dart';
import 'package:sugid/screens/home/home_screen.dart';
import 'package:sugid/screens/portal_landing_screen.dart';
import 'package:sugid/screens/report/report_screen.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/firebase_citizen_auth_service.dart';
import 'package:sugid/services/firebase_incident_repository.dart';
import 'package:sugid/services/firebase_staff_auth_service.dart';
import 'package:sugid/services/incident_service.dart';
import 'package:sugid/widgets/admin_nav_bar.dart';
import 'package:sugid/widgets/app_nav_bar.dart';
import 'package:sugid/widgets/dispatcher_nav_bar.dart';

void main() {
  testWidgets('portal landing opens the selected experience', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const PortalLandingScreen(),
        routes: {
          '/citizen': (_) => const Scaffold(body: Text('Citizen preview')),
          '/emergency': (_) => const Scaffold(body: Text('Emergency hotlines page')),
          '/login': (_) => const Scaffold(body: Text('Staff sign-in page')),
        },
      ),
    );

    expect(find.text('Open the citizen app'), findsOneWidget);
    expect(find.text('Emergency hotlines'), findsOneWidget);
    expect(find.text('Staff sign-in'), findsWidgets);

    await tester.ensureVisible(find.text('Staff sign-in').first);
    await tester.tap(find.text('Staff sign-in').first);
    await tester.pumpAndSettle();

    expect(find.text('Staff sign-in page'), findsOneWidget);
  });

  testWidgets('citizen entry displays Firebase sign-in options', (
    tester,
  ) async {
    final auth = AuthProvider(AuthService(useDemoSession: false));

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp(
          home: const CitizenEntryScreen(),
          routes: {
            '/citizen': (_) => const Scaffold(body: Text('Citizen home')),
            '/citizen/signup': (_) =>
                const Scaffold(body: Text('Citizen sign-up')),
            '/citizen/reset': (_) =>
                const Scaffold(body: Text('Citizen password reset')),
          },
        ),
      ),
    );

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Create a new citizen account'), findsOneWidget);
    expect(auth.currentUser, isNull);

    await tester.ensureVisible(find.text('Create a new citizen account'));
    await tester.tap(find.text('Create a new citizen account'));
    await tester.pumpAndSettle();

    expect(find.text('Citizen sign-up'), findsOneWidget);
    expect(auth.currentUser, isNull);
  });

  testWidgets(
    'citizen forgot password routes to reset without creating a session',
    (tester) async {
      final auth = AuthProvider(AuthService(useDemoSession: false));

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: auth,
          child: MaterialApp(
            home: const CitizenEntryScreen(),
            routes: {
              '/citizen/reset': (_) =>
                  const Scaffold(body: Text('Firebase citizen reset')),
            },
          ),
        ),
      );

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Sign In'), findsOneWidget);
      expect(auth.currentUser, isNull);
      await tester.ensureVisible(find.text('Forgot password?'));
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();

      expect(find.text('Firebase citizen reset'), findsOneWidget);
      expect(auth.currentUser, isNull);
    },
  );

  testWidgets('staff sign-in renders without a role picker', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>(
        create: (_) => AuthProvider(AuthService(useDemoSession: false)),
        child: const MaterialApp(home: LoginScreen(isStaffPortal: true)),
      ),
    );

    expect(find.text('Staff sign-in'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Not staff? Open the citizen app'), findsOneWidget);
    expect(find.text('SIGN IN AS DISPATCHER'), findsNothing);
  });

  group('Agency dashboard route guard (BUG-006)', () {
    Future<void> pumpAgencyRoute(
      WidgetTester tester, {
      UserModel? user,
    }) async {
      final authService = AuthService(useDemoSession: false);
      if (user != null) {
        authService.setCurrentUser(user);
      }
      final authProvider = AuthProvider(authService);
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: authProvider,
          child: Builder(
            builder: (context) {
              final app = const SugidApp().build(context) as MaterialApp;
              final agencyRouteBuilder = app.routes!['/agency/dashboard']!;
              return MaterialApp(
                home: Builder(builder: agencyRouteBuilder),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'redirects unauthenticated access to staff sign-in',
      (tester) async {
        await pumpAgencyRoute(tester);

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(AgencyDashboard), findsNothing);
      },
    );

    testWidgets(
      'blocks authenticated citizen from accessing /agency/dashboard',
      (tester) async {
        await pumpAgencyRoute(
          tester,
          user: UserModel(
            uid: 'citizen-001',
            email: '',
            fullName: 'Juan Dela Cruz',
            phoneNumber: '+639171234567',
            role: 'citizen',
            isActive: true,
            createdAt: DateTime(2026, 10, 21),
          ),
        );

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(AgencyDashboard), findsNothing);
      },
    );

    testWidgets(
      'blocks authenticated dispatcher from accessing /agency/dashboard',
      (tester) async {
        await pumpAgencyRoute(
          tester,
          user: UserModel(
            uid: 'disp-001',
            email: 'dispatcher@cdrrmo.gov.ph',
            fullName: 'Dispatcher One',
            role: 'dispatcher',
            isActive: true,
            createdAt: DateTime(2026, 10, 21),
          ),
        );

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(AgencyDashboard), findsNothing);
      },
    );

    testWidgets(
      'blocks inactive agency staff from accessing /agency/dashboard',
      (tester) async {
        await pumpAgencyRoute(
          tester,
          user: UserModel(
            uid: 'agency-inactive-001',
            email: 'inactive@icer.gov.ph',
            fullName: 'Inactive Responder',
            role: 'agency',
            department: 'ICER',
            isActive: false,
            createdAt: DateTime(2026, 10, 21),
          ),
        );

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(AgencyDashboard), findsNothing);
      },
    );

    testWidgets(
      'allows authorized active agency staff to reach AgencyDashboard',
      (tester) async {
        await pumpAgencyRoute(
          tester,
          user: UserModel(
            uid: 'agency-active-001',
            email: 'responder@icer.gov.ph',
            fullName: 'Active Responder',
            role: 'agency',
            isActive: true,
            createdAt: DateTime(2026, 10, 21),
          ),
        );

        expect(find.byType(AgencyDashboard), findsOneWidget);
        expect(find.byType(LoginScreen), findsNothing);
      },
    );
  });

  group('AUTH-02 Route Protection, Restoration Gates, and Logout Navigation', () {
    UserModel makeUser({
      required String role,
      bool isActive = true,
      String? department,
    }) {
      return UserModel(
        uid: '$role-uid-1',
        email: role == 'citizen' ? '' : '$role@iloilo.gov.ph',
        fullName: 'Test $role',
        phoneNumber: role == 'citizen' ? '+639171234567' : null,
        role: role,
        department: department,
        isActive: isActive,
        createdAt: DateTime(2026, 12, 1),
      );
    }

    Future<Widget> resolveRouteWidget(
      WidgetTester tester, {
      required String routeName,
      required AuthProvider authProvider,
    }) async {
      late Widget resolved;
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: authProvider,
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                final app = const SugidApp().build(context) as MaterialApp;
                resolved = app.routes![routeName]!(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      return resolved;
    }

    testWidgets(
      'protects /report and /profile: blocks signed-out, inactive citizen, and staff; allows active citizen',
      (tester) async {
        for (final route in ['/report', '/profile']) {
          final signedOutAuth = AuthProvider(AuthService(useDemoSession: false));
          expect(
            await resolveRouteWidget(
              tester,
              routeName: route,
              authProvider: signedOutAuth,
            ),
            isA<CitizenEntryScreen>(),
          );

          final inactiveService = AuthService(useDemoSession: false)
            ..setCurrentUser(makeUser(role: 'citizen', isActive: false));
          expect(
            await resolveRouteWidget(
              tester,
              routeName: route,
              authProvider: AuthProvider(inactiveService),
            ),
            isA<CitizenEntryScreen>(),
          );

          final staffService = AuthService(useDemoSession: false)
            ..setCurrentUser(makeUser(role: 'dispatcher', isActive: true));
          expect(
            await resolveRouteWidget(
              tester,
              routeName: route,
              authProvider: AuthProvider(staffService),
            ),
            isA<DispatcherDashboard>(),
          );

          final citizenService = AuthService(useDemoSession: false)
            ..setCurrentUser(makeUser(role: 'citizen', isActive: true));
          final resolved = await resolveRouteWidget(
            tester,
            routeName: route,
            authProvider: AuthProvider(citizenService),
          );
          if (route == '/report') {
            expect(resolved, isA<ReportScreen>());
          } else {
            expect(resolved, isA<ProfileScreen>());
          }
        }
      },
    );

    testWidgets(
      'preserves public access to /citizen, /citizen/signup, /citizen/reset, /citizen/account, and /incident-detail when signed out',
      (tester) async {
        final signedOutAuth = AuthProvider(AuthService(useDemoSession: false));

        expect(
          await resolveRouteWidget(
            tester,
            routeName: '/citizen',
            authProvider: signedOutAuth,
          ),
          isA<HomeScreen>(),
        );
        expect(
          await resolveRouteWidget(
            tester,
            routeName: '/citizen/signup',
            authProvider: signedOutAuth,
          ),
          isA<CitizenAccountScreen>(),
        );
        expect(
          await resolveRouteWidget(
            tester,
            routeName: '/citizen/reset',
            authProvider: signedOutAuth,
          ),
          isA<CitizenAccountScreen>(),
        );
        expect(
          await resolveRouteWidget(
            tester,
            routeName: '/citizen/account',
            authProvider: signedOutAuth,
          ),
          isA<CitizenAccountScreen>(),
        );
        expect(
          await resolveRouteWidget(
            tester,
            routeName: '/incident-detail',
            authProvider: signedOutAuth,
          ),
          isA<IncidentDetailScreen>(),
        );
      },
    );

    testWidgets(
      'enforces /dispatcher/dashboard and /admin/dashboard role and active-status route guards',
      (tester) async {
        final unauth = AuthProvider(AuthService(useDemoSession: false));
        expect(
          await resolveRouteWidget(
            tester,
            routeName: '/dispatcher/dashboard',
            authProvider: unauth,
          ),
          isA<LoginScreen>(),
        );

        for (final blocked in [
          makeUser(role: 'citizen'),
          makeUser(
            role: 'agency',
            department: AppConstants.canonicalAgencies.first,
          ),
          makeUser(role: 'dispatcher', isActive: false),
        ]) {
          final svc = AuthService(useDemoSession: false)
            ..setCurrentUser(blocked);
          expect(
            await resolveRouteWidget(
              tester,
              routeName: '/dispatcher/dashboard',
              authProvider: AuthProvider(svc),
            ),
            isA<LoginScreen>(),
          );
        }

        for (final allowed in [
          makeUser(role: 'dispatcher', isActive: true),
          makeUser(role: 'admin', isActive: true),
        ]) {
          final svc = AuthService(useDemoSession: false)
            ..setCurrentUser(allowed);
          expect(
            await resolveRouteWidget(
              tester,
              routeName: '/dispatcher/dashboard',
              authProvider: AuthProvider(svc),
            ),
            isA<DispatcherDashboard>(),
          );
        }

        for (final blocked in [
          makeUser(role: 'citizen'),
          makeUser(role: 'dispatcher'),
          makeUser(
            role: 'agency',
            department: AppConstants.canonicalAgencies.first,
          ),
          makeUser(role: 'admin', isActive: false),
        ]) {
          final svc = AuthService(useDemoSession: false)
            ..setCurrentUser(blocked);
          expect(
            await resolveRouteWidget(
              tester,
              routeName: '/admin/dashboard',
              authProvider: AuthProvider(svc),
            ),
            isA<LoginScreen>(),
          );
        }

        final adminSvc = AuthService(useDemoSession: false)
          ..setCurrentUser(makeUser(role: 'admin', isActive: true));
        expect(
          await resolveRouteWidget(
            tester,
            routeName: '/admin/dashboard',
            authProvider: AuthProvider(adminSvc),
          ),
          isA<AdminDashboard>(),
        );
      },
    );

    testWidgets(
      'gates protected routes behind loading state while restoration is pending and transitions when restored',
      (tester) async {
        final citizenCompleter = Completer<UserModel?>();
        final staffCompleter = Completer<UserModel?>();
        final activeCitizen = makeUser(role: 'citizen', isActive: true);

        final fakeCitizenAuth = _ControllableCitizenAuthService(
          onRestore: () => citizenCompleter.future,
        );
        final fakeStaffAuth = _ControllableStaffAuthService(
          onRestore: () => staffCompleter.future,
        );
        final authProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: fakeCitizenAuth,
          firebaseStaffAuthService: fakeStaffAuth,
        );
        final incidentProvider = IncidentProvider(IncidentService());
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
            ],
            child: Builder(
              builder: (context) {
                final app = const SugidApp().build(context) as MaterialApp;
                return MaterialApp(
                  home: Builder(builder: app.routes!['/profile']!),
                );
              },
            ),
          ),
        );

        expect(find.byKey(const Key('auth-restoration-loading')), findsOneWidget);
        expect(find.byType(ProfileScreen), findsNothing);
        expect(find.byType(CitizenEntryScreen), findsNothing);

        staffCompleter.complete(null);
        citizenCompleter.complete(activeCitizen);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('auth-restoration-loading')), findsNothing);
        expect(find.byType(ProfileScreen), findsOneWidget);
      },
    );

    testWidgets(
      'transient restoration failure shows Retry and Sign out without granting access, and Retry recovers cleanly',
      (tester) async {
        var attempts = 0;
        final activeCitizen = makeUser(role: 'citizen', isActive: true);

        final fakeCitizenAuth = _ControllableCitizenAuthService(
          onRestore: () async {
            attempts++;
            if (attempts == 1) {
              throw Exception('Temporary network outage');
            }
            return activeCitizen;
          },
        );
        final fakeStaffAuth = _ControllableStaffAuthService(
          onRestore: () async => null,
        );
        final authProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: fakeCitizenAuth,
          firebaseStaffAuthService: fakeStaffAuth,
        );
        final incidentProvider = IncidentProvider(IncidentService());
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
            ],
            child: Builder(
              builder: (context) {
                final app = const SugidApp().build(context) as MaterialApp;
                return MaterialApp(
                  home: Builder(builder: app.routes!['/profile']!),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('auth-restoration-error')), findsOneWidget);
        expect(find.byType(ProfileScreen), findsNothing);
        expect(fakeCitizenAuth.signOutCount, 0);

        await tester.tap(find.byKey(const Key('auth-restoration-retry-button')));
        await tester.pumpAndSettle();

        expect(find.byType(ProfileScreen), findsOneWidget);
        expect(fakeCitizenAuth.signOutCount, 0);
      },
    );

    testWidgets(
      'explicit Sign out on restoration error screen awaits logout and returns to signed-out entry',
      (tester) async {
        final signOutCompleter = Completer<void>();
        final fakeCitizenAuth = _ControllableCitizenAuthService(
          onRestore: () async => throw Exception('Temporary network outage'),
          onSignOut: () => signOutCompleter.future,
        );
        final fakeStaffAuth = _ControllableStaffAuthService(
          onRestore: () async => null,
        );
        final authProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: fakeCitizenAuth,
          firebaseStaffAuthService: fakeStaffAuth,
        );
        addTearDown(authProvider.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: authProvider,
            child: Builder(
              builder: (context) {
                final app = const SugidApp().build(context) as MaterialApp;
                return MaterialApp(
                  home: Builder(builder: app.routes!['/profile']!),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('auth-restoration-error')), findsOneWidget);
        await tester.tap(find.byKey(const Key('auth-restoration-signout-button')));
        await tester.pump();

        expect(find.byKey(const Key('auth-restoration-error')), findsOneWidget);

        signOutCompleter.complete();
        await tester.pumpAndSettle();

        expect(fakeCitizenAuth.signOutCount, 1);
        expect(find.byType(CitizenEntryScreen), findsOneWidget);
      },
    );

    testWidgets(
      'AdminNavBar and DispatcherNavBar await auth.logout before navigating and clear prior route stack',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final isAdmin in [true, false]) {
          final staffUser = makeUser(
            role: isAdmin ? 'admin' : 'dispatcher',
            isActive: true,
          );
          final logoutCompleter = Completer<void>();
          final fakeStaffAuth = _ControllableStaffAuthService(
            onRestore: () async => staffUser,
            onSignOut: () => logoutCompleter.future,
          );
          final authProvider = AuthProvider(
            AuthService(useDemoSession: false),
            firebaseStaffAuthService: fakeStaffAuth,
          );
          addTearDown(authProvider.dispose);
          await tester.pump();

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
                          builder: (_) => Scaffold(
                            appBar: isAdmin
                                ? const AdminNavBar()
                                : const DispatcherNavBar(),
                            body: const Text('Protected workspace'),
                          ),
                        ),
                      ),
                      child: const Text('Push protected'),
                    ),
                  ),
                ),
                routes: {
                  '/login': (_) => const Scaffold(body: Text('Staff Login')),
                },
              ),
            ),
          );

          await tester.tap(find.text('Push protected'));
          await tester.pumpAndSettle();
          expect(find.text('Protected workspace'), findsOneWidget);

          await tester.tap(find.text(isAdmin ? 'Exit Admin' : 'Exit EOC'));
          await tester.pump();

          expect(find.text('Protected workspace'), findsOneWidget);
          expect(find.text('Staff Login'), findsNothing);

          logoutCompleter.complete();
          await tester.pumpAndSettle();

          expect(fakeStaffAuth.signOutCount, 1);
          expect(find.text('Staff Login'), findsOneWidget);
          final nav = tester.state<NavigatorState>(find.byType(Navigator));
          expect(nav.canPop(), isFalse);
        }
      },
    );

    test(
      'IncidentProvider clears selected private incident when authenticated user logs out',
      () {
        final citizen = makeUser(role: 'citizen', isActive: true);
        final privateIncident = IncidentModel(
          id: 'INC-PRIVATE-999',
          reporterId: citizen.uid,
          reporterName: citizen.fullName,
          reporterPhone: citizen.phoneNumber ?? '',
          category: 'Fire',
          description: 'Private citizen incident selected before logout.',
          latitude: 10.72,
          longitude: 122.56,
          barangay: 'Jaro - Democracia',
          status: AppConstants.statusPending,
          priority: AppConstants.priorityHigh,
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
        );
        final repo = _FakeSignedInIncidentRepository(<IncidentModel>[
          privateIncident,
        ]);
        final provider = IncidentProvider(
          IncidentService(),
          firebaseRepository: repo,
        );
        addTearDown(provider.dispose);

        provider.setAuthenticatedUser(citizen);
        provider.selectIncident(privateIncident);
        expect(provider.selectedIncident?.id, 'INC-PRIVATE-999');

        provider.setAuthenticatedUser(null);
        expect(provider.selectedIncident, isNull);
        expect(provider.usesFirebase, isFalse);
      },
    );
  });

  group('AUTH-03 Auth Entry Route Guards, OTP Recovery, and Public Emergency Access', () {
    UserModel makeUser({
      required String role,
      bool isActive = true,
      String? department,
    }) {
      return UserModel(
        uid: '$role-auth3-uid',
        email: role == 'citizen' ? '' : '$role@iloilo.gov.ph',
        fullName: 'Test $role',
        phoneNumber: role == 'citizen' ? '+639171234567' : null,
        role: role,
        department: department,
        isActive: isActive,
        createdAt: DateTime(2026, 12, 1),
      );
    }

    Future<Widget> resolveRouteWidget(
      WidgetTester tester, {
      required String routeName,
      required AuthProvider authProvider,
    }) async {
      late Widget resolved;
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: authProvider,
          child: MaterialApp(
            key: UniqueKey(),
            home: Builder(
              builder: (context) {
                final app = const SugidApp().build(context) as MaterialApp;
                resolved = app.routes![routeName]!(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      return resolved;
    }

    testWidgets(
      'gates auth and OTP routes during restoring and transientError, while keeping /emergency accessible offline',
      (tester) async {
        final staffCompleter = Completer<UserModel?>();
        final citizenCompleter = Completer<UserModel?>();
        final authProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseStaffAuthService: _ControllableStaffAuthService(
            onRestore: () => staffCompleter.future,
          ),
          firebaseCitizenAuthService: _ControllableCitizenAuthService(
            onRestore: () => citizenCompleter.future,
          ),
        );
        addTearDown(authProvider.dispose);

        const gatedRoutes = [
          '/login',
          '/portal/login',
          '/citizen/login',
          '/citizen/signup',
          '/citizen/reset',
          '/citizen/account',
          '/citizen',
          '/incident-detail',
        ];

        for (final route in gatedRoutes) {
          final widget = await resolveRouteWidget(
            tester,
            routeName: route,
            authProvider: authProvider,
          );
          expect(
            widget.runtimeType.toString(),
            '_AuthRestorationLoadingScreen',
            reason: '$route should show loading gate during restoration',
          );
        }

        expect(
          await resolveRouteWidget(
            tester,
            routeName: '/emergency',
            authProvider: authProvider,
          ),
          isA<EmergencyResourcesScreen>(),
        );

        staffCompleter.complete(null);
        citizenCompleter.completeError(Exception('Temporary network outage'));
        await tester.pump();

        for (final route in gatedRoutes) {
          final widget = await resolveRouteWidget(
            tester,
            routeName: route,
            authProvider: authProvider,
          );
          expect(
            widget.runtimeType.toString(),
            '_AuthRestorationErrorScreen',
            reason: '$route should show Retry/Sign out during transientError',
          );
        }

        expect(
          await resolveRouteWidget(
            tester,
            routeName: '/emergency',
            authProvider: authProvider,
          ),
          isA<EmergencyResourcesScreen>(),
        );
      },
    );

    testWidgets(
      'OTP signup route recovers from transientError via explicit Sign out without AUTH-01 dead-end',
      (tester) async {
        final fakeCitizenAuth = _ControllableCitizenAuthService(
          onRestore: () async => throw Exception('Temporary network outage'),
        );
        final fakeStaffAuth = _ControllableStaffAuthService(
          onRestore: () async => null,
        );
        final authProvider = AuthProvider(
          AuthService(useDemoSession: false),
          firebaseCitizenAuthService: fakeCitizenAuth,
          firebaseStaffAuthService: fakeStaffAuth,
        );
        addTearDown(authProvider.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: authProvider,
            child: Builder(
              builder: (context) {
                final app = const SugidApp().build(context) as MaterialApp;
                return MaterialApp(
                  home: Builder(builder: app.routes!['/citizen/signup']!),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('auth-restoration-error')), findsOneWidget);
        expect(find.byType(CitizenAccountScreen), findsNothing);

        await tester.tap(find.byKey(const Key('auth-restoration-signout-button')));
        await tester.pumpAndSettle();

        expect(fakeCitizenAuth.signOutCount, 1);
        expect(find.byType(CitizenAccountScreen), findsOneWidget);
      },
    );

    testWidgets(
      'redirects already-authenticated active users away from login and OTP entry routes',
      (tester) async {
        final citizenService = AuthService(useDemoSession: false)
          ..setCurrentUser(makeUser(role: 'citizen', isActive: true));
        final citizenAuth = AuthProvider(citizenService);
        addTearDown(citizenAuth.dispose);

        for (final route in [
          '/login',
          '/portal/login',
          '/citizen/login',
          '/citizen/signup',
          '/citizen/reset',
          '/citizen/account',
        ]) {
          expect(
            await resolveRouteWidget(
              tester,
              routeName: route,
              authProvider: citizenAuth,
            ),
            isA<HomeScreen>(),
            reason: 'Active citizen on $route should redirect to HomeScreen',
          );
        }

        final dispatcherService = AuthService(useDemoSession: false)
          ..setCurrentUser(makeUser(role: 'dispatcher', isActive: true));
        final dispatcherAuth = AuthProvider(dispatcherService);
        addTearDown(dispatcherAuth.dispose);

        for (final route in [
          '/login',
          '/portal/login',
          '/citizen/login',
          '/citizen/signup',
          '/citizen/reset',
          '/citizen/account',
        ]) {
          expect(
            await resolveRouteWidget(
              tester,
              routeName: route,
              authProvider: dispatcherAuth,
            ),
            isA<DispatcherDashboard>(),
            reason:
                'Active dispatcher on $route should redirect to DispatcherDashboard',
          );
        }
      },
    );
  });

  group('UI-01A CitizenEntryScreen Emergency Access, AppNavBar Cleanup, and ProfileScreen States', () {
    testWidgets(
      'CitizenEntryScreen opens /emergency without login and does not show a looping root Back button on mobile',
      (tester) async {
        final auth = AuthProvider(AuthService(useDemoSession: false));
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: auth,
            child: MaterialApp(
              home: const CitizenEntryScreen(),
              routes: {
                '/emergency': (_) => const EmergencyResourcesScreen(),
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Back'), findsNothing);

        final emergencyButton = find.byKey(
          const Key('citizen-entry-emergency-button'),
        );
        expect(emergencyButton, findsOneWidget);
        await tester.ensureVisible(emergencyButton);
        await tester.tap(emergencyButton);
        await tester.pumpAndSettle();

        expect(find.byType(EmergencyResourcesScreen), findsOneWidget);
        expect(find.text('Call 911'), findsOneWidget);
      },
    );

    testWidgets(
      'CitizenEntryScreen Back button pops cleanly when pushed onto a navigation stack',
      (tester) async {
        final auth = AuthProvider(AuthService(useDemoSession: false));
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: auth,
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CitizenEntryScreen(),
                      ),
                    ),
                    child: const Text('Open Citizen Sign In'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Citizen Sign In'));
        await tester.pumpAndSettle();
        expect(find.byType(CitizenEntryScreen), findsOneWidget);
        expect(find.byTooltip('Back'), findsOneWidget);

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Open Citizen Sign In'), findsOneWidget);
        expect(find.byType(CitizenEntryScreen), findsNothing);
      },
    );

    testWidgets(
      'AppNavBar removes developer LAN/QR preview and hides Citizen sign in when authenticated',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final signedOutAuth = AuthProvider(AuthService(useDemoSession: false));
        addTearDown(signedOutAuth.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: signedOutAuth,
            child: const MaterialApp(
              home: Scaffold(appBar: AppNavBar(activeRoute: '/incident-detail')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Citizen sign in'), findsOneWidget);
        expect(find.byIcon(Icons.phone_iphone_rounded), findsNothing);
        expect(find.byTooltip('View on Mobile Phone (QR & LAN Link)'), findsNothing);

        final signedInService = AuthService(useDemoSession: false)
          ..setCurrentUser(
            UserModel(
              uid: 'cit-nav-1',
              email: '',
              fullName: 'Elena Reyes',
              phoneNumber: '+639171234567',
              role: 'citizen',
              isActive: true,
              createdAt: DateTime(2026, 12, 1),
            ),
          );
        final signedInAuth = AuthProvider(signedInService);
        addTearDown(signedInAuth.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: signedInAuth,
            child: const MaterialApp(
              home: Scaffold(appBar: AppNavBar(activeRoute: '/profile')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Citizen sign in'), findsNothing);
        expect(find.byIcon(Icons.phone_iphone_rounded), findsNothing);
      },
    );

    testWidgets(
      'ProfileScreen safely renders blank citizen name avatar, shows Firebase loading/sync states, and supports Back navigation',
      (tester) async {
        final blankNameCitizen = UserModel(
          uid: 'cit-blank-name',
          email: '',
          fullName: '   ',
          phoneNumber: '+639171234567',
          role: 'citizen',
          barangay: 'Jaro - Plaza Rizal',
          isActive: true,
          createdAt: DateTime(2026, 12, 1),
        );
        final authService = AuthService(useDemoSession: false)
          ..setCurrentUser(blankNameCitizen);
        final authProvider = AuthProvider(authService);
        final pendingRepo = _PendingProfileIncidentRepository();
        final incidentProvider = IncidentProvider(
          IncidentService(),
          firebaseRepository: pendingRepo,
        )..setAuthenticatedUser(blankNameCitizen);
        addTearDown(authProvider.dispose);
        addTearDown(incidentProvider.dispose);
        addTearDown(pendingRepo.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<IncidentProvider>.value(
                value: incidentProvider,
              ),
            ],
            child: MaterialApp(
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
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        expect(find.text('U'), findsOneWidget);
        expect(find.byKey(const Key('profile-reports-loading')), findsOneWidget);
        expect(
          find.text('You have not submitted any emergency reports yet.'),
          findsNothing,
        );

        pendingRepo.controller.addError(StateError('sync-failed'));
        await tester.pump();
        expect(find.textContaining('Could not load live incidents'), findsOneWidget);

        await tester.tap(find.byKey(const Key('profile-back-button')));
        await tester.pumpAndSettle();
        expect(find.text('Open Profile'), findsOneWidget);
      },
    );
  });
}

class _PendingProfileIncidentRepository extends Fake
    implements FirebaseIncidentRepository {
  final StreamController<List<IncidentModel>> controller =
      StreamController<List<IncidentModel>>.broadcast();

  @override
  bool isSignedInAs(UserModel user) => true;

  @override
  Stream<List<IncidentModel>> watchIncidents(UserModel user) =>
      controller.stream;

  Future<void> dispose() => controller.close();
}

class _ControllableCitizenAuthService extends Fake
    implements FirebaseCitizenAuthService {
  _ControllableCitizenAuthService({
    required this.onRestore,
    this.onSignOut,
  });

  final Future<UserModel?> Function() onRestore;
  final Future<void> Function()? onSignOut;
  int signOutCount = 0;

  @override
  String? get currentUid => null;

  @override
  Future<UserModel?> restoreSession() => onRestore();

  @override
  Future<void> cancelCitizenSignUp() async {}

  @override
  Future<void> cancelCitizenPasswordReset() async {}

  @override
  Future<void> signOut({String? expectedUid}) async {
    signOutCount++;
    if (onSignOut != null) {
      await onSignOut!();
    }
  }
}

class _ControllableStaffAuthService extends Fake
    implements FirebaseStaffAuthService {
  _ControllableStaffAuthService({
    required this.onRestore,
    this.onSignOut,
  });

  final Future<UserModel?> Function() onRestore;
  final Future<void> Function()? onSignOut;
  int signOutCount = 0;

  @override
  String? get currentUid => null;

  @override
  Future<UserModel?> restoreSession({bool forceRefresh = false}) => onRestore();

  @override
  Future<void> signOut({String? expectedUid}) async {
    signOutCount++;
    if (onSignOut != null) {
      await onSignOut!();
    }
  }
}

class _FakeSignedInIncidentRepository extends Fake
    implements FirebaseIncidentRepository {
  _FakeSignedInIncidentRepository(this._incidents);

  final List<IncidentModel> _incidents;

  @override
  bool isSignedInAs(UserModel user) => true;

  @override
  Stream<List<IncidentModel>> watchIncidents(UserModel user) =>
      Stream<List<IncidentModel>>.value(_incidents);
}
