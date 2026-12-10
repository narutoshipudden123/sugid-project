import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sugid/models/user_model.dart';
import 'package:sugid/providers/advisory_provider.dart';
import 'package:sugid/providers/auth_provider.dart';
import 'package:sugid/providers/incident_provider.dart';
import 'package:sugid/screens/admin/admin_dashboard.dart';
import 'package:sugid/services/advisory_service.dart';
import 'package:sugid/services/auth_service.dart';
import 'package:sugid/services/incident_service.dart';

UserModel _adminUser({
  String uid = 'admin-uid-test-01',
  String fullName = 'Chief Roberto Villanueva',
  String email = 'roberto.admin@iloilocity.test',
  String? department = 'CDRRMO Command',
  bool isActive = true,
}) => UserModel(
  uid: uid,
  email: email,
  fullName: fullName,
  role: 'admin',
  department: department,
  isActive: isActive,
  createdAt: DateTime(2026, 12, 1),
);

Future<void> _pumpAdminDashboard(
  WidgetTester tester, {
  required UserModel user,
  Size surfaceSize = const Size(1280, 900),
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final authService = AuthService(useDemoSession: false);
  authService.setCurrentUser(user);
  final authProvider = AuthProvider(authService);
  final incidentProvider = IncidentProvider(IncidentService());
  final advisoryProvider = AdvisoryProvider(AdvisoryService());

  addTearDown(incidentProvider.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
        ChangeNotifierProvider<IncidentProvider>.value(value: incidentProvider),
        ChangeNotifierProvider<AdvisoryProvider>.value(value: advisoryProvider),
      ],
      child: const MaterialApp(home: AdminDashboard()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('AdminDashboard Authorized Personnel tab', () {
    testWidgets(
      'removes fabricated staff rows and displays signed-in admin and honest CLI notice',
      (tester) async {
        final admin = _adminUser();
        await _pumpAdminDashboard(tester, user: admin);

        await tester.tap(find.text('Authorized Personnel'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Dan Ramirez'), findsNothing);
        expect(find.textContaining('Claire Ledesma'), findsNothing);
        expect(find.textContaining('Mark Alvarez'), findsNothing);
        expect(find.textContaining('Elena Gomez'), findsNothing);
        expect(find.text('Add staff account'), findsNothing);

        expect(
          find.byKey(const Key('admin-personnel-current-admin-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('admin-personnel-management-notice')),
          findsOneWidget,
        );
        expect(find.text('Chief Roberto Villanueva'), findsWidgets);
        expect(find.text('ADMIN'), findsOneWidget);
        expect(find.text('ACTIVE'), findsOneWidget);
        expect(find.textContaining(admin.uid), findsNothing);
        expect(find.textContaining('Firebase Authentication'), findsWidgets);
        expect(find.textContaining('npm run staff:claims'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders Personnel tab without overflow on narrow viewport',
      (tester) async {
        await _pumpAdminDashboard(
          tester,
          user: _adminUser(),
          surfaceSize: const Size(420, 840),
        );

        await tester.tap(find.text('Authorized Personnel'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('admin-personnel-current-admin-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('admin-personnel-management-notice')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
