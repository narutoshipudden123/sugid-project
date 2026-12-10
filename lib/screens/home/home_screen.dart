import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/constants.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/incident_provider.dart';
import '../../models/incident_model.dart';
import '../../models/user_model.dart';
import '../../services/js_bridge_service.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/incident_sync_banner.dart';
import '../../widgets/skeleton_loader.dart';
import '../dispatcher/dispatcher_dashboard.dart';
import '../admin/admin_dashboard.dart';
import '../agency/agency_dashboard.dart';
import '../citizen/citizen_notifications_screen.dart';
import '../citizen/emergency_resources_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialNavIndex = 0});

  @visibleForTesting
  final int initialNavIndex;

  @visibleForTesting
  static String formatRelativeTime(DateTime dt, {DateTime? now}) {
    final diff = (now ?? DateTime.now()).difference(dt);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} mins ago';
    if (diff.inHours < 24) return '${diff.inHours} hrs ago';
    return '${diff.inDays} days ago';
  }

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _activityStatusFilter = 'All';
  late int _navIndex;
  IncidentProvider? _notificationProvider;
  final Set<String> _seenReportEvents = {};
  bool _notificationSnapshotInitialized = false;
  String? _notificationUserId;

  static bool _isActiveIncidentStatus(String status) {
    final normalized = status.toLowerCase();
    return normalized != AppConstants.statusResolved.toLowerCase() &&
        normalized != AppConstants.statusRejected.toLowerCase();
  }

  @override
  void initState() {
    super.initState();
    _navIndex = widget.initialNavIndex;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<IncidentProvider>();
    if (identical(provider, _notificationProvider)) return;
    _notificationProvider?.removeListener(_observeReportUpdates);
    _notificationProvider = provider;
    _notificationSnapshotInitialized = false;
    _seenReportEvents.clear();
    provider.addListener(_observeReportUpdates);
    _observeReportUpdates();
  }

  @override
  void dispose() {
    _notificationProvider?.removeListener(_observeReportUpdates);
    super.dispose();
  }

  void _observeReportUpdates() {
    final provider = _notificationProvider;
    final user = context.read<AuthProvider>().currentUser;
    if (_notificationUserId != user?.uid) {
      _notificationUserId = user?.uid;
      _notificationSnapshotInitialized = false;
      _seenReportEvents.clear();
    }
    if (provider == null ||
        !provider.hasLoadedIncidents ||
        user?.isCitizen != true) {
      return;
    }
    final reports = provider.userReports(user!.uid);
    if (!_notificationSnapshotInitialized) {
      for (final report in reports) {
        _seenReportEvents.addAll(
          report.statusHistory.map(
            (event) => _reportEventKey(report.id, event),
          ),
        );
      }
      _notificationSnapshotInitialized = true;
      return;
    }

    if (!provider.usesFirebase) return;
    for (final report in reports) {
      for (final event in report.statusHistory) {
        final eventKey = _reportEventKey(report.id, event);
        if (_seenReportEvents.add(eventKey) &&
            event.status != AppConstants.statusPending &&
            report.isServerConfirmed) {
          JsBridgeService.showEmergencyNotification(
            'SUGID report update: ${event.status}',
            '${report.category} report ${report.id}: ${event.note ?? event.status}',
          );
        }
      }
    }
  }

  String _reportEventKey(String incidentId, StatusHistoryItem event) =>
      '$incidentId|${event.timestamp.microsecondsSinceEpoch}|${event.status}|${event.note ?? ''}';

  String _getSalutation() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) {
      return 'Maayong aga,';
    } else if (hour >= 12 && hour < 18) {
      return 'Maayong hapon,';
    } else {
      return 'Maayong gab-i,';
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();

    final role = authProvider.currentUser?.role.trim().toLowerCase();
    if (role == 'admin') {
      return const AdminDashboard();
    }
    if (role == 'dispatcher') {
      return const DispatcherDashboard();
    }
    if (role == 'agency') {
      return const AgencyDashboard();
    }

    final incidentProvider = context.watch<IncidentProvider>();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Stack(
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                        const IncidentSyncBanner(),
                      if (_navIndex == 0) ...[
                        _buildScenicHeader(context, authProvider),
                        _buildHomeTab(
                          context,
                          incidentProvider,
                          authProvider,
                        ),
                      ] else if (_navIndex == 1) ...[
                        _buildActivityTab(context, incidentProvider, authProvider),
                      ] else if (_navIndex == 2) ...[
                        const EmergencyResourcesScreen(embedded: true),
                      ] else if (_navIndex == 3) ...[
                        _buildAccountTab(context, authProvider),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            Positioned(
              left: 0,
              right: 0,
              bottom: 12,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: _buildBottomNavigationBar(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScenicHeader(BuildContext context, AuthProvider auth) {
    final user = auth.currentUser;
    final salutation = user == null
        ? _getSalutation().replaceAll(',', '')
        : _getSalutation();
    final userName = user?.fullName ?? 'Welcome to SUGID';

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/images/header_home.jpg',
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => CustomPaint(
                painter: ScenicHeaderPainter(),
              ),
            ),
          ),

          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    const Color(0xFF000000).withValues(alpha: 0.35),
                    const Color(0xFF000000).withValues(alpha: 0.15),
                    const Color(0xFFF8FAFC).withValues(alpha: 0.85),
                    const Color(0xFFF8FAFC),
                  ],
                  stops: const [0.0, 0.45, 0.85, 1.0],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            salutation,
                            style: const TextStyle(
                              color: Color(0xFFFFFFFF),
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              shadows: [
                                Shadow(
                                  color: Color(0x73000000),
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            userName,
                            style: const TextStyle(
                              fontFamily: 'Roboto',
                              color: Color(0xFFFFFFFF),
                              fontSize: 32,
                              fontWeight: FontWeight.w700,
                              fontStyle: FontStyle.italic,
                              letterSpacing: 0.5,
                              shadows: [
                                Shadow(
                                  color: Color(0x73000000),
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    InkWell(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const CitizenNotificationsScreen(),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(22),
                      child: Semantics(
                        button: true,
                        label: 'Open report notifications',
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFEF3C7),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x42000000),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.notifications_outlined,
                            color: Color(0xFFD97706),
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHomeTab(
    BuildContext context,
    IncidentProvider incidentProvider,
    AuthProvider authProvider,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => Navigator.pushNamed(context, '/report'),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: const [
                  BoxShadow(color: Color(0x0A000000), blurRadius: 10, offset: Offset(0, 3)),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.campaign_rounded, color: Color(0xFFEF4444), size: 28),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Report an Issue',
                          style: TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Help improve our city by letting us know about emergencies and hazards in your area.',
                          style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Color(0xFF94A3B8), size: 22),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          _buildResolvedReportsSection(context, incidentProvider, authProvider),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _buildResolvedReportsSection(
    BuildContext context,
    IncidentProvider incidentProvider,
    AuthProvider authProvider,
  ) {
    final user = authProvider.currentUser;
    final isSignedInCitizen = user?.isCitizen == true;
    final isSignedOutFirebase =
        incidentProvider.isFirebaseConfigured && !isSignedInCitizen;
    final isLoadingReports =
        incidentProvider.usesFirebase && !incidentProvider.hasLoadedIncidents;

    final scopedIncidents = isSignedInCitizen
        ? incidentProvider.userReports(user!.uid)
        : (isSignedOutFirebase
              ? const <IncidentModel>[]
              : incidentProvider.allIncidents);

    final resolvedIncidents = scopedIncidents
        .where(
          (inc) =>
              inc.status.toLowerCase() ==
              AppConstants.statusResolved.toLowerCase(),
        )
        .toList();

    final sectionTitle = isSignedInCitizen || isSignedOutFirebase
        ? 'Your Resolved Reports'
        : 'Demo Resolved Reports';
    final sectionSubtitle = isSignedOutFirebase
        ? 'Sign in to view your resolved incident reports'
        : (isLoadingReports
              ? 'Loading your resolved reports...'
              : (isSignedInCitizen
                    ? '${resolvedIncidents.length} of your report${resolvedIncidents.length == 1 ? "" : "s"} resolved'
                    : '${resolvedIncidents.length} sample resolved report${resolvedIncidents.length == 1 ? "" : "s"}'));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFD1FAE5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 16),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sectionTitle,
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    sectionSubtitle,
                    style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
                  ),
                ],
              ),
            ),
            if (!isSignedOutFirebase)
              InkWell(
                onTap: () {
                  setState(() {
                    _navIndex = 1;
                    _activityStatusFilter = 'Resolved';
                  });
                },
                borderRadius: BorderRadius.circular(6),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    children: [
                      Text(
                        'View All',
                        style: TextStyle(color: Color(0xFF0066FF), fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      Icon(Icons.chevron_right_rounded, color: Color(0xFF0066FF), size: 16),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),

        if (isSignedOutFirebase)
          Container(
            key: const Key('home-signed-out-reports-card'),
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sign in to view your reports',
                  style: TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Your submitted incidents and resolution updates appear here once you sign in.',
                  style: TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('home-sign-in-button'),
                  onPressed: () => Navigator.pushNamed(context, '/citizen/login'),
                  child: const Text('Citizen Sign In'),
                ),
              ],
            ),
          )
        else if (isLoadingReports)
          const KeyedSubtree(
            key: Key('home-resolved-loading'),
            child: IncidentCardSkeletonList(itemCount: 2, compact: true),
          )
        else if (resolvedIncidents.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Center(
              child: Text(
                'None of your submitted reports have been resolved yet.',
                style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: resolvedIncidents.take(4).length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, idx) {
              final inc = resolvedIncidents[idx];
              return ResolvedIncidentCard(
                incident: inc,
                onTap: () {
                  incidentProvider.selectIncident(inc);
                  Navigator.pushNamed(context, '/incident-detail');
                },
              );
            },
          ),
      ],
    );
  }

  Widget _buildActivityTab(
    BuildContext context,
    IncidentProvider incidentProvider,
    AuthProvider authProvider,
  ) {
    final user = authProvider.currentUser;
    final isSignedInCitizen = user?.isCitizen == true;
    final isSignedOutFirebase =
        incidentProvider.isFirebaseConfigured && !isSignedInCitizen;
    final isLoadingReports =
        incidentProvider.usesFirebase && !incidentProvider.hasLoadedIncidents;

    final allIncidents = isSignedInCitizen
        ? incidentProvider.userReports(user!.uid)
        : (isSignedOutFirebase
              ? const <IncidentModel>[]
              : incidentProvider.allIncidents);
    final activeCount =
        allIncidents.where((i) => _isActiveIncidentStatus(i.status)).length;
    final resolvedCount = allIncidents
        .where(
          (i) =>
              i.status.toLowerCase() ==
              AppConstants.statusResolved.toLowerCase(),
        )
        .length;
    final rejectedCount = allIncidents
        .where(
          (i) =>
              i.status.toLowerCase() ==
              AppConstants.statusRejected.toLowerCase(),
        )
        .length;

    final filteredHistory = allIncidents.where((inc) {
      if (_activityStatusFilter == 'Active') {
        return _isActiveIncidentStatus(inc.status);
      } else if (_activityStatusFilter == 'Resolved') {
        return inc.status.toLowerCase() ==
            AppConstants.statusResolved.toLowerCase();
      } else if (_activityStatusFilter == 'Rejected') {
        return inc.status.toLowerCase() ==
            AppConstants.statusRejected.toLowerCase();
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          height: 160,
          margin: const EdgeInsets.only(bottom: 16),
          decoration: const BoxDecoration(
            color: Color(0xFFF8FAFC),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: Image.asset(
                  'assets/images/header_activity.jpg',
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(color: const Color(0xFFF1F5F9)),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF000000).withValues(alpha: 0.35),
                        const Color(0xFF000000).withValues(alpha: 0.15),
                        const Color(0xFFF8FAFC).withValues(alpha: 0.85),
                        const Color(0xFFF8FAFC),
                      ],
                      stops: const [0.0, 0.45, 0.85, 1.0],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Activity & Report History',
                          style: TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Track incident reports, dispatch status & resolution history',
                          style: TextStyle(
                            color: Color(0xFF475569),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: isSignedOutFirebase
              ? Container(
                  key: const Key('activity-signed-out-card'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(
                        Icons.assignment_outlined,
                        color: Color(0xFF0066FF),
                        size: 40,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Sign in to view your report history',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Your submitted incident reports and live status updates are private to your account.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        key: const Key('activity-sign-in-button'),
                        onPressed: () =>
                            Navigator.pushNamed(context, '/citizen/login'),
                        child: const Text('Citizen Sign In'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () =>
                            Navigator.pushNamed(context, '/citizen/signup'),
                        child: const Text('Create an account'),
                      ),
                    ],
                  ),
                )
              : isLoadingReports
              ? const KeyedSubtree(
                  key: Key('activity-loading'),
                  child: IncidentCardSkeletonList(itemCount: 3),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFFFF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        boxShadow: [
                          BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.03), blurRadius: 6, offset: const Offset(0, 2)),
                        ],
                      ),
                      child: Column(
                        children: [
                          Text('${allIncidents.length}', style: const TextStyle(color: Color(0xFF0F172A), fontSize: 18, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 2),
                          const Text('Total Logged', style: TextStyle(color: Color(0xFF64748B), fontSize: 11, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFFFF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                        boxShadow: [
                          BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.03), blurRadius: 6, offset: const Offset(0, 2)),
                        ],
                      ),
                      child: Column(
                        children: [
                          Text('$activeCount', style: const TextStyle(color: Color(0xFF0284C7), fontSize: 18, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 2),
                          const Text('Under Dispatch', style: TextStyle(color: Color(0xFF0284C7), fontSize: 11, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFFFF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                        boxShadow: [
                          BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.03), blurRadius: 6, offset: const Offset(0, 2)),
                        ],
                      ),
                      child: Column(
                        children: [
                          Text('$resolvedCount', style: const TextStyle(color: Color(0xFF059669), fontSize: 18, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 2),
                          const Text('Resolved', style: TextStyle(color: Color(0xFF059669), fontSize: 11, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildActivityFilterPill('All Reports (${allIncidents.length})', 'All'),
                    const SizedBox(width: 8),
                    _buildActivityFilterPill('Active / Dispatched ($activeCount)', 'Active'),
                    const SizedBox(width: 8),
                    _buildActivityFilterPill('Resolved History ($resolvedCount)', 'Resolved'),
                    if (rejectedCount > 0 ||
                        _activityStatusFilter == 'Rejected') ...[
                      const SizedBox(width: 8),
                      _buildActivityFilterPill(
                        'Rejected ($rejectedCount)',
                        'Rejected',
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'INCIDENT REPORT HISTORY',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${filteredHistory.length} Record${filteredHistory.length == 1 ? '' : 's'}',
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              if (filteredHistory.isEmpty)
                Container(
                  padding: const EdgeInsets.all(28),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.folder_open_rounded, color: Color(0xFF94A3B8), size: 40),
                      const SizedBox(height: 10),
                      const Text(
                        'No Incidents in this Category',
                        style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'No reports currently match the selected filter status.',
                        style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        onPressed: () => setState(() => _activityStatusFilter = 'All'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF1F5F9),
                          foregroundColor: const Color(0xFF0F172A),
                          elevation: 0,
                        ),
                        child: const Text('Reset Filter'),
                      ),
                    ],
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: filteredHistory.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, idx) {
                    final inc = filteredHistory[idx];
                    final isResolved =
                        inc.status.toLowerCase() ==
                        AppConstants.statusResolved.toLowerCase();
                    final isRejected =
                        inc.status.toLowerCase() ==
                        AppConstants.statusRejected.toLowerCase();
                    final trimmedNotes = inc.resolutionNotes?.trim();

                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFFFF),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isResolved
                              ? const Color(0xFFA7F3D0)
                              : (isRejected
                                    ? const Color(0xFFFCA5A5)
                                    : const Color(0xFFE2E8F0)),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF000000).withValues(alpha: 0.03),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: inc.categoryColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(inc.categoryIcon, color: inc.categoryColor, size: 14),
                                    const SizedBox(width: 4),
                                    Text(
                                      inc.category.toUpperCase(),
                                      style: TextStyle(color: inc.categoryColor, fontWeight: FontWeight.w800, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '#${inc.id}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Color(0xFF64748B), fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(width: 8),
                              StatusBadge(status: inc.status),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (!inc.isServerConfirmed)
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFFDE68A),
                                ),
                              ),
                              child: const Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.cloud_upload_outlined,
                                    color: Color(0xFF92400E),
                                    size: 18,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Not confirmed by the server. Do not assume responders received this report. Contact them directly if the situation is urgent.',
                                      style: TextStyle(
                                        color: Color(0xFF78350F),
                                        fontSize: 12,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          Row(
                            children: [
                              const Icon(Icons.location_on_rounded, color: Color(0xFF0284C7), size: 16),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  inc.barangay,
                                  style: const TextStyle(color: Color(0xFF0F172A), fontSize: 14, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),

                          Text(
                            inc.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFF334155), fontSize: 13, height: 1.35),
                          ),

                          if (inc.assignedAgency != null) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFBBF7D0)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.local_shipping_outlined, color: Color(0xFF16A34A), size: 14),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Responding: ${inc.assignedAgency}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Color(0xFF15803D), fontSize: 11, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          if (trimmedNotes != null &&
                              trimmedNotes.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              key: Key(
                                isRejected
                                    ? 'activity-rejection-reason-${inc.id}'
                                    : 'activity-resolution-note-${inc.id}',
                              ),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: isRejected
                                    ? const Color(0xFFFEF2F2)
                                    : const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isRejected
                                      ? const Color(0xFFFCA5A5)
                                      : const Color(0xFFA7F3D0),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    isRejected
                                        ? Icons.cancel_rounded
                                        : Icons.task_alt_rounded,
                                    color: isRejected
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF059669),
                                    size: 15,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      isRejected
                                          ? 'Rejection Reason: $trimmedNotes'
                                          : 'Resolution: $trimmedNotes',
                                      style: TextStyle(
                                        color: isRejected
                                            ? const Color(0xFF991B1B)
                                            : const Color(0xFF065F46),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          const SizedBox(height: 12),
                          const Divider(color: Color(0xFFF1F5F9), height: 1),
                          const SizedBox(height: 10),

                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.access_time_rounded, color: Color(0xFF64748B), size: 13),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            'Reported ${_formatTime(inc.createdAt)}',
                                            key: Key('activity-reported-time-${inc.id}'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(color: Color(0xFF64748B), fontSize: 11, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (inc.incidentTime != null) ...[
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          const Icon(Icons.event_outlined, color: Color(0xFF475569), size: 13),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              'Occurred ${_formatTime(inc.incidentTime!)}',
                                              key: Key('activity-occurred-time-${inc.id}'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(color: Color(0xFF475569), fontSize: 11, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: () {
                                  context.read<IncidentProvider>().selectIncident(inc);
                                  Navigator.pushNamed(context, '/incident-detail');
                                },
                                borderRadius: BorderRadius.circular(6),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                  child: Row(
                                    children: [
                                      Text(
                                        'View Full Details',
                                        style: TextStyle(color: Color(0xFF0066FF), fontSize: 12, fontWeight: FontWeight.w800),
                                      ),
                                      SizedBox(width: 2),
                                      Icon(Icons.arrow_forward_ios_rounded, color: Color(0xFF0066FF), size: 11),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActivityFilterPill(String label, String statusKey) {
    final isSelected = _activityStatusFilter == statusKey;
    return InkWell(
      onTap: () => setState(() => _activityStatusFilter = statusKey),
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF0066FF) : const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? const Color(0xFF0066FF) : const Color(0xFFE2E8F0),
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(color: const Color(0xFF0066FF).withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 2)),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? const Color(0xFFFFFFFF) : const Color(0xFF475569),
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildAccountTab(BuildContext context, AuthProvider auth) {
    final user = auth.currentUser;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          height: 150,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'assets/images/header_account.jpg',
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const ColoredBox(color: Color(0xFF1E293B)),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0x40000000), Color(0xBF000000)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      'Account',
                      style: textTheme.headlineSmall?.copyWith(
                        color: const Color(0xFFFFFFFF),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Your profile and sign-in',
                      style: textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFFFFFFFF),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (user == null)
                _buildSignedOutCard(context, textTheme)
              else
                _buildProfileCard(context, user, textTheme),
              const SizedBox(height: 18),

              _buildAccountGroupCard(
                title: 'Legal',
                items: [
                  _AccountItem(
                    icon: Icons.description_outlined,
                    label: 'Terms and Conditions',
                    onTap: () => _showInfoMessage(
                      'The Terms and Conditions are not available in the app yet.',
                    ),
                  ),
                  _AccountItem(
                    icon: Icons.shield_outlined,
                    label: 'Privacy Policy',
                    onTap: () => _showInfoMessage(
                      'The Privacy Policy is not available in the app yet.',
                    ),
                  ),
                ],
              ),

              if (user != null) ...[
                const SizedBox(height: 16),
                _buildAccountGroupCard(
                  title: 'Account',
                  items: [
                    _AccountItem(
                      icon: Icons.person_remove_outlined,
                      label: 'Delete my account',
                      onTap: () => _showDeleteAccountInfo(context),
                    ),
                    _AccountItem(
                      icon: Icons.logout_rounded,
                      iconColor: const Color(0xFFB91C1C),
                      label: 'Sign out',
                      labelColor: const Color(0xFFB91C1C),
                      onTap: () async {
                        try {
                          await auth.logout();
                          if (!context.mounted) return;
                          Navigator.of(context).pushNamedAndRemoveUntil(
                            '/citizen/login',
                            (route) => false,
                          );
                        } catch (e) {
                          if (!context.mounted) return;
                          _showInfoMessage('Could not sign out: $e');
                        }
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProfileCard(
    BuildContext context,
    UserModel user,
    TextTheme textTheme,
  ) {
    final name = user.fullName.trim();
    final phone = user.phoneNumber?.trim() ?? '';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFE5F0FF),
              shape: BoxShape.circle,
            ),
            child: ExcludeSemantics(
              child: Text(
                name.isEmpty ? '?' : name[0].toUpperCase(),
                style: const TextStyle(
                  color: Color(0xFF0066FF),
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Citizen' : name,
                  style: textTheme.titleMedium?.copyWith(fontSize: 18),
                ),
                if (phone.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    phone,
                    style: textTheme.bodyMedium?.copyWith(
                      color: const Color(0xFF475569),
                    ),
                  ),
                ],
                if (user.email.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    user.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () => Navigator.pushNamed(context, '/profile'),
            child: const Text('Edit'),
          ),
        ],
      ),
    );
  }

  Widget _buildSignedOutCard(BuildContext context, TextTheme textTheme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("You're not signed in", style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Sign in to send reports and follow their progress.',
            style: textTheme.bodyMedium?.copyWith(color: const Color(0xFF475569)),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pushNamed(context, '/citizen/login'),
              child: const Text('Sign in'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => Navigator.pushNamed(context, '/citizen/signup'),
              child: const Text('Create an account'),
            ),
          ),
        ],
      ),
    );
  }

  void _showInfoMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _showDeleteAccountInfo(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete my account'),
        content: const Text(
          'Account deletion cannot be requested in the app yet. '
          'Nothing has been sent or deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountGroupCard({
    required String title,
    required List<_AccountItem> items,
  }) {
    return Material(
      color: const Color(0xFFFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Text(
              title,
              style: const TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 18, endIndent: 18),
            InkWell(
              onTap: items[i].onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Icon(
                        items[i].icon,
                        color: items[i].iconColor ?? const Color(0xFF475569),
                        size: 22,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          items[i].label,
                          style: TextStyle(
                            color: items[i].labelColor ?? const Color(0xFF0F172A),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const ExcludeSemantics(
                        child: Icon(
                          Icons.chevron_right,
                          color: Color(0xFF64748B),
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomNavigationBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: const Color(0xFFFFFFFF),
        elevation: 6,
        shadowColor: const Color(0x40000000),
        shape: const StadiumBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: [
              _buildNavItem(
                icon: Icons.home_outlined,
                activeIcon: Icons.home_rounded,
                label: 'Home',
                index: 0,
              ),
              _buildNavItem(
                icon: Icons.assignment_outlined,
                activeIcon: Icons.assignment_rounded,
                label: 'Activity',
                index: 1,
              ),
              _buildNavItem(
                icon: Icons.phone_in_talk_outlined,
                activeIcon: Icons.phone_in_talk_rounded,
                label: 'Emergency',
                index: 2,
                emergency: true,
              ),
              _buildNavItem(
                icon: Icons.person_outline_rounded,
                activeIcon: Icons.person_rounded,
                label: 'Account',
                index: 3,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required int index,
    bool emergency = false,
  }) {
    final isSelected = _navIndex == index;
    final accent = emergency ? const Color(0xFFDC2626) : const Color(0xFF0066FF);
    final foreground = isSelected || emergency ? accent : const Color(0xFF475569);
    final selectedFill = emergency ? const Color(0xFFFEF2F2) : const Color(0xFFE5F0FF);

    return Expanded(
      child: Semantics(
        button: true,
        selected: isSelected,
        label: label,
        child: InkWell(
          onTap: () => setState(() => _navIndex = index),
          customBorder: const StadiumBorder(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            height: 54,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: isSelected ? selectedFill : const Color(0x00000000),
              borderRadius: BorderRadius.circular(27),
            ),
            child: ExcludeSemantics(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isSelected ? activeIcon : icon,
                    color: foreground,
                    size: 24,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 12,
                      fontWeight: isSelected
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) => HomeScreen.formatRelativeTime(dt);
}

@visibleForTesting
class ResolvedIncidentCard extends StatelessWidget {
  const ResolvedIncidentCard({
    super.key,
    required this.incident,
    required this.onTap,
  });

  final IncidentModel incident;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inc = incident;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFA7F3D0)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF000000).withValues(alpha: 0.02),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: inc.categoryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(inc.categoryIcon, color: inc.categoryColor, size: 13),
                      const SizedBox(width: 4),
                      Text(
                        inc.category.toUpperCase(),
                        style: TextStyle(
                          color: inc.categoryColor,
                          fontWeight: FontWeight.w800,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    inc.barangay,
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1FAE5),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 11,
                        color: Color(0xFF047857),
                      ),
                      SizedBox(width: 4),
                      Text(
                        'RESOLVED',
                        style: TextStyle(
                          color: Color(0xFF047857),
                          fontWeight: FontWeight.w800,
                          fontSize: 10,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              inc.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF334155),
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
            if (inc.resolutionNotes != null && inc.resolutionNotes!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Text(
                  'Outcome: ${inc.resolutionNotes}',
                  style: const TextStyle(
                    color: Color(0xFF065F46),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                if (inc.assignedAgency != null) ...[
                  const Icon(
                    Icons.shield_outlined,
                    size: 12,
                    color: Color(0xFF16A34A),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      inc.assignedAgency!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF15803D),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else
                  const Spacer(),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: Color(0xFF94A3B8),
                ),
                const Text(
                  'View Details',
                  style: TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ScenicHeaderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final skyPaint = Paint()
      ..shader = const LinearGradient(
        colors: [
          Color(0xFF86D3C8),
          Color(0xFF52B3A8),
          Color(0xFF2A8A80),
        ],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), skyPaint);

    final sunCenter = Offset(size.width * 0.36, size.height * 0.44);
    final sunGlowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFFBEB).withValues(alpha: 0.95),
          const Color(0xFFFEF3C7).withValues(alpha: 0.45),
          const Color(0x00000000),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: 46));
    canvas.drawCircle(sunCenter, 46, sunGlowPaint);

    final distantMountainPaint = Paint()
      ..color = const Color(0xFF42A69A).withValues(alpha: 0.75);
    final distantPath = Path();
    distantPath.moveTo(0, size.height * 0.52);
    distantPath.quadraticBezierTo(size.width * 0.22, size.height * 0.42, size.width * 0.48, size.height * 0.50);
    distantPath.quadraticBezierTo(size.width * 0.74, size.height * 0.58, size.width, size.height * 0.44);
    distantPath.lineTo(size.width, size.height);
    distantPath.lineTo(0, size.height);
    distantPath.close();
    canvas.drawPath(distantPath, distantMountainPaint);

    final midMountainPaint = Paint()..color = const Color(0xFF1E6F68);
    final midPath = Path();
    midPath.moveTo(0, size.height * 0.62);
    midPath.quadraticBezierTo(size.width * 0.32, size.height * 0.52, size.width * 0.62, size.height * 0.62);
    midPath.quadraticBezierTo(size.width * 0.84, size.height * 0.70, size.width, size.height * 0.58);
    midPath.lineTo(size.width, size.height);
    midPath.lineTo(0, size.height);
    midPath.close();
    canvas.drawPath(midPath, midMountainPaint);

    final fgPaint = Paint()
      ..shader = const LinearGradient(
        colors: [
          Color(0xFF52B3A8),
          Color(0xFFF8FAFC),
        ],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Rect.fromLTWH(0, size.height * 0.68, size.width, size.height * 0.32));
    final fgPath = Path();
    fgPath.moveTo(0, size.height * 0.74);
    fgPath.quadraticBezierTo(size.width * 0.38, size.height * 0.66, size.width * 0.76, size.height * 0.78);
    fgPath.quadraticBezierTo(size.width * 0.92, size.height * 0.82, size.width, size.height * 0.75);
    fgPath.lineTo(size.width, size.height);
    fgPath.lineTo(0, size.height);
    fgPath.close();
    canvas.drawPath(fgPath, fgPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AccountItem {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final Color? labelColor;
  final VoidCallback onTap;

  const _AccountItem({
    required this.icon,
    this.iconColor,
    required this.label,
    this.labelColor,
    required this.onTap,
  });
}

class ChurchScenicPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final skyPaint = Paint()
      ..shader = const LinearGradient(
        colors: [
          Color(0xFF93C5FD),
          Color(0xFFBFDBFE),
          Color(0xFFDBEAFE),
          Color(0xFFF8FAFC),
        ],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.45, 0.8, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), skyPaint);

    final churchPaint = Paint()..color = const Color(0xFF64748B).withValues(alpha: 0.25);
    final tw = size.width * 0.72;

    final towerPath = Path();
    towerPath.moveTo(tw, size.height);
    towerPath.lineTo(tw, size.height * 0.26);
    towerPath.lineTo(tw + 18, size.height * 0.18);
    towerPath.lineTo(tw + 36, size.height * 0.26);
    towerPath.lineTo(tw + 36, size.height);
    towerPath.close();
    canvas.drawPath(towerPath, churchPaint);

    final domePath = Path();
    domePath.moveTo(tw - 90, size.height);
    domePath.lineTo(tw - 90, size.height * 0.52);
    domePath.quadraticBezierTo(tw - 45, size.height * 0.38, tw, size.height * 0.52);
    domePath.lineTo(tw, size.height);
    domePath.close();
    canvas.drawPath(domePath, churchPaint);

    final treePaint = Paint()..color = const Color(0xFF10B981).withValues(alpha: 0.30);
    canvas.drawCircle(Offset(size.width * 0.18, size.height * 0.65), 52, treePaint);
    canvas.drawCircle(Offset(size.width * 0.44, size.height * 0.70), 44, treePaint);
    canvas.drawCircle(Offset(size.width * 0.90, size.height * 0.62), 48, treePaint);

    final overlayPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          const Color(0x00000000),
          const Color(0xFFF8FAFC).withValues(alpha: 0.85),
          const Color(0xFFF8FAFC),
        ],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.65, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), overlayPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
