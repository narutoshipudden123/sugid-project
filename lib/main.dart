import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

import 'config/constants.dart';
import 'config/theme.dart';
import 'providers/advisory_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/incident_provider.dart';
import 'screens/admin/admin_dashboard.dart';
import 'screens/agency/agency_dashboard.dart';
import 'screens/auth/citizen_account_screen.dart';
import 'screens/auth/citizen_entry_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/citizen/emergency_resources_screen.dart';
import 'screens/citizen/incident_detail_screen.dart';
import 'screens/citizen/profile_screen.dart';
import 'screens/dispatcher/dispatcher_dashboard.dart';
import 'screens/home/home_screen.dart';
import 'screens/portal_landing_screen.dart';
import 'screens/report/report_screen.dart';
import 'services/advisory_service.dart';
import 'services/auth_service.dart';
import 'services/firebase_citizen_auth_service.dart';
import 'services/firebase_incident_repository.dart';
import 'services/firebase_emulator_config.dart';
import 'services/firebase_staff_auth_service.dart';
import 'services/firebase_units_repository.dart';
import 'services/incident_service.dart';
import 'widgets/skeleton_loader.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MapboxOptions.setAccessToken(AppConstants.mapboxAccessToken);
  final firebaseInitOptions = FirebaseEmulatorConfig.resolveInitOptions();
  if (firebaseInitOptions == null) {
    await Firebase.initializeApp();
  } else {
    await Firebase.initializeApp(options: firebaseInitOptions);
  }
  await FirebaseEmulatorConfig.connect();

  final firebaseAuth = FirebaseAuth.instance;
  if (kIsWeb) {
    await firebaseAuth.setPersistence(Persistence.LOCAL);
  }
  FirebaseFirestore.instance.settings = Settings(
    persistenceEnabled: true,
    webPersistentTabManager: kIsWeb
        ? const WebPersistentMultipleTabManager()
        : null,
  );

  final authService = AuthService(useDemoSession: false);
  final firebaseCitizenAuthService = FirebaseCitizenAuthService(
    auth: firebaseAuth,
    firestore: FirebaseFirestore.instance,
  );
  final firebaseStaffAuthService = FirebaseStaffAuthService(firebaseAuth);
  final firebaseIncidentRepository = FirebaseIncidentRepository(
    firestore: FirebaseFirestore.instance,
    auth: firebaseAuth,
  );
  final firebaseUnitsRepository = FirebaseUnitsRepository(
    firestore: FirebaseFirestore.instance,
    auth: firebaseAuth,
  );
  final incidentService = IncidentService();
  final advisoryService = AdvisoryService();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => AuthProvider(
            authService,
            firebaseCitizenAuthService: firebaseCitizenAuthService,
            firebaseStaffAuthService: firebaseStaffAuthService,
          ),
        ),
        ChangeNotifierProxyProvider<AuthProvider, IncidentProvider>(
          create: (_) => IncidentProvider(
            incidentService,
            firebaseRepository: firebaseIncidentRepository,
          ),
          update: (_, auth, incidents) {
            final provider = incidents!;
            provider.setAuthenticatedUser(auth.currentUser);
            return provider;
          },
        ),
        Provider<FirebaseUnitsRepository>.value(value: firebaseUnitsRepository),
        ChangeNotifierProvider(
          create: (_) => AdvisoryProvider(advisoryService),
        ),
      ],
      child: const SugidApp(),
    ),
  );
}

class SugidApp extends StatelessWidget {
  const SugidApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '${AppConstants.appName} — ${AppConstants.appTagline}',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, constraints) {
            const minViewportWidth = 360.0;
            if (constraints.maxWidth >= minViewportWidth ||
                !constraints.hasBoundedWidth ||
                !constraints.hasBoundedHeight) {
              return child;
            }
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: minViewportWidth,
                height: constraints.maxHeight,
                child: child,
              ),
            );
          },
        );
      },
      initialRoute: '/',
      routes: {
        '/': _rootRoute,
        '/citizen': (context) =>
            _citizenPublicRoute(context, const HomeScreen()),
        '/emergency': (context) => const EmergencyResourcesScreen(),
        '/report': (context) =>
            _citizenProtectedRoute(context, const ReportScreen()),
        '/dispatcher/dashboard': (context) =>
            _staffRoute(context, 'dispatcher', const DispatcherDashboard()),
        '/admin/dashboard': (context) =>
            _staffRoute(context, 'admin', const AdminDashboard()),
        '/agency/dashboard': (context) =>
            _staffRoute(context, 'agency', const AgencyDashboard()),
        '/incident-detail': (context) =>
            _citizenPublicRoute(context, const IncidentDetailScreen()),
        '/profile': (context) =>
            _citizenProtectedRoute(context, const ProfileScreen()),
        '/login': (context) =>
            _authEntryRoute(context, const LoginScreen(isStaffPortal: true)),
        '/portal/login': (context) =>
            _authEntryRoute(context, const LoginScreen(isStaffPortal: true)),
        '/citizen/login': (context) =>
            _authEntryRoute(context, const CitizenEntryScreen()),
        '/citizen/signup': (context) => _authEntryRoute(
          context,
          const CitizenAccountScreen(start: CitizenAccountStart.signUp),
        ),
        '/citizen/reset': (context) => _authEntryRoute(
          context,
          const CitizenAccountScreen(start: CitizenAccountStart.resetPassword),
        ),
        '/citizen/account': (context) =>
            _authEntryRoute(context, const CitizenAccountScreen()),
      },
    );
  }
}

Widget _rootRoute(BuildContext context) {
  final auth = context.watch<AuthProvider>();
  if (auth.isRestoring) {
    return const _AuthRestorationLoadingScreen();
  }
  if (auth.hasTransientRestorationError && auth.currentUser == null) {
    return const _AuthRestorationErrorScreen();
  }
  final user = auth.currentUser;
  if (user != null && user.isActive) return _homeRoute(context);

  if (kIsWeb) {
    return const PortalLandingScreen();
  } else {
    return const CitizenEntryScreen();
  }
}

Widget _homeRoute(BuildContext context) {
  final role = context.watch<AuthProvider>().currentUser?.role;
  return switch (role) {
    'dispatcher' => const DispatcherDashboard(),
    'admin' => const AdminDashboard(),
    'agency' => const AgencyDashboard(),
    _ => const HomeScreen(),
  };
}

Widget _citizenPublicRoute(BuildContext context, Widget screen) {
  final auth = context.watch<AuthProvider>();
  if (auth.isRestoring) {
    return const _AuthRestorationLoadingScreen();
  }
  if (auth.hasTransientRestorationError && auth.currentUser == null) {
    return const _AuthRestorationErrorScreen();
  }
  final user = auth.currentUser;
  return user == null || user.isCitizen ? screen : _homeRoute(context);
}

Widget _authEntryRoute(BuildContext context, Widget screen) {
  final auth = context.watch<AuthProvider>();
  if (auth.isRestoring) {
    return const _AuthRestorationLoadingScreen();
  }
  if (auth.hasTransientRestorationError && auth.currentUser == null) {
    return const _AuthRestorationErrorScreen();
  }
  final user = auth.currentUser;
  if (user != null && user.isActive) {
    return _homeRoute(context);
  }
  return screen;
}

Widget _citizenProtectedRoute(BuildContext context, Widget screen) {
  final auth = context.watch<AuthProvider>();
  if (auth.isRestoring) {
    return const _AuthRestorationLoadingScreen();
  }
  if (auth.hasTransientRestorationError && auth.currentUser == null) {
    return const _AuthRestorationErrorScreen();
  }
  final user = auth.currentUser;
  if (user == null) {
    return const CitizenEntryScreen();
  }
  if (!user.isCitizen) {
    return _homeRoute(context);
  }
  if (!user.isActive) {
    return const CitizenEntryScreen();
  }
  return screen;
}

Widget _staffRoute(BuildContext context, String role, Widget screen) {
  final auth = context.watch<AuthProvider>();
  if (auth.isRestoring) {
    return const _AuthRestorationLoadingScreen();
  }
  if (auth.hasTransientRestorationError && auth.currentUser == null) {
    return const _AuthRestorationErrorScreen();
  }
  final user = auth.currentUser;
  final roleAuthorized = role == 'dispatcher'
      ? user?.role == 'dispatcher' || user?.role == 'admin'
      : user?.role == role;
  final authorized = user != null && user.isActive && roleAuthorized;
  return authorized ? screen : const LoginScreen(isStaffPortal: true);
}

class _AuthRestorationLoadingScreen extends StatelessWidget {
  const _AuthRestorationLoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      key: Key('auth-restoration-loading'),
      backgroundColor: Color(0xFFF8FAFC),
      body: PageRestorationSkeleton(),
    );
  }
}

class _AuthRestorationErrorScreen extends StatelessWidget {
  const _AuthRestorationErrorScreen();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final message =
        auth.errorMessage ??
        'We could not verify your existing session right now.';

    return Scaffold(
      key: const Key('auth-restoration-error'),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 48,
                  color: AppTheme.textMuted,
                ),
                const SizedBox(height: 16),
                Text(
                  'Session verification interrupted',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppTheme.textMuted,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('auth-restoration-retry-button'),
                  onPressed: auth.isRestoring
                      ? null
                      : () => auth.retrySessionRestoration(),
                  child: const Text('Retry session check'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const Key('auth-restoration-signout-button'),
                  onPressed: () async {
                    try {
                      await auth.logout();
                    } catch (e) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Could not sign out: $e'),
                          backgroundColor: AppTheme.fireRed,
                        ),
                      );
                    }
                  },
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
