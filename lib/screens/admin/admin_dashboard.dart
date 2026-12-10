import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/constants.dart';
import '../../config/theme.dart';
import '../../models/incident_model.dart';
import '../../models/user_model.dart';
import '../../providers/advisory_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/incident_provider.dart';
import '../../widgets/admin_nav_bar.dart';
import '../../widgets/live_map_canvas.dart';
import '../../widgets/incident_sync_banner.dart';
import '../../widgets/skeleton_loader.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  final _advisoryTitleController = TextEditingController();
  final _advisoryContentController = TextEditingController();
  String _advisorySeverity = 'Warning';
  String _targetDistrict = 'ALL';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _advisoryTitleController.dispose();
    _advisoryContentController.dispose();
    super.dispose();
  }

  void _broadcastAdvisory() async {
    if (_advisoryTitleController.text.trim().isEmpty ||
        _advisoryContentController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please fill out both the headline and body of the advisory.',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    final advisoryProvider = context.read<AdvisoryProvider>();

    final success = await advisoryProvider.broadcastAdvisory(
      title: _advisoryTitleController.text.trim(),
      content: _advisoryContentController.text.trim(),
      severity: _advisorySeverity,
      targetBarangays: [_targetDistrict],
      authorName: auth.currentUser?.fullName ?? 'Executive Director',
    );

    if (success && mounted) {
      _advisoryTitleController.clear();
      _advisoryContentController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Public Safety Advisory Broadcast Published!'),
          backgroundColor: Color(0xFF047857),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    if (user == null || !user.isActive || !user.isAdmin) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(title: const Text('Admin access unavailable')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Sign in with an authorized administrator account to access system administration.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final incidentProvider = context.watch<IncidentProvider>();
    final advisoryProvider = context.watch<AdvisoryProvider>();

    final incidents = incidentProvider.allIncidents;
    final advisories = advisoryProvider.allAdvisories;

    final isCompact = MediaQuery.sizeOf(context).width < 680;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: const AdminNavBar(),
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isCompact ? 16 : 28,
          vertical: isCompact ? 16 : 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const IncidentSyncBanner(),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF7C3AED).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF7C3AED)),
                  ),
                  child: const Icon(
                    Icons.admin_panel_settings_rounded,
                    color: Color(0xFFA78BFA),
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Executive Administration Console',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'Staff Authorization, Public Safety Advisories & Incident Intelligence',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xFF475569),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: TabBar(
                controller: _tabController,
                tabAlignment: TabAlignment.start,
                indicatorColor: const Color(0xFF0066FF),
                labelColor: const Color(0xFF0066FF),
                unselectedLabelColor: const Color(0xFF475569),
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
                isScrollable: true,
                tabs: const [
                  Tab(
                    icon: Icon(Icons.analytics_outlined),
                    text: 'Incident Analytics',
                  ),
                  Tab(
                    icon: Icon(Icons.map_outlined),
                    text: 'Live Incident Map',
                  ),
                  Tab(
                    icon: Icon(Icons.campaign_outlined),
                    text: 'Public Advisories',
                  ),
                  Tab(
                    icon: Icon(Icons.badge_outlined),
                    text: 'Authorized Personnel',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            SizedBox(
              height: 600,
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildAnalyticsTab(incidents),
                  _buildIncidentMap(incidents, incidentProvider),
                  _buildAdvisoriesTab(advisories),
                  _buildPersonnelTab(user),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncidentMap(
    List<IncidentModel> incidents,
    IncidentProvider incidentProvider,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: LiveMapCanvas(
        incidents: incidents,
        selectedIncident: incidentProvider.selectedIncident,
        onSelectIncident: incidentProvider.selectIncident,
      ),
    );
  }

  Widget _buildAnalyticsTab(List<dynamic> incidents) {
    final incidentProvider = context.watch<IncidentProvider>();
    if (incidentProvider.usesFirebase && !incidentProvider.hasLoadedIncidents) {
      return const AnalyticsSkeleton();
    }
    final fireCount = incidents.where((e) => e.category == 'Fire').length;
    final floodCount = incidents.where((e) => e.category == 'Flood').length;
    final accidentCount = incidents
        .where((e) => e.category == 'Accident')
        .length;
    final hazardCount = incidents.where((e) => e.category == 'Hazard').length;
    final resolvedCount = incidents
        .where((e) => e.status == AppConstants.statusResolved)
        .length;
    final pendingCount = incidents
        .where((e) => e.status == AppConstants.statusPending)
        .length;
    final inResponseCount = incidents
        .where(
          (e) =>
              e.status == AppConstants.statusVerified ||
              e.status == AppConstants.statusDispatched ||
              e.status == AppConstants.statusAcknowledged ||
              e.status == AppConstants.statusInProgress,
        )
        .length;

    final statCards = [
      _analyticStatCard(
        'Fire Emergencies',
        fireCount,
        const Color(0xFFDC2626),
        Icons.local_fire_department,
      ),
      _analyticStatCard(
        'Flood Reports',
        floodCount,
        const Color(0xFF0369A1),
        Icons.water_damage,
      ),
      _analyticStatCard(
        'Vehicular Collisions',
        accidentCount,
        const Color(0xFFD97706),
        Icons.car_crash,
      ),
      _analyticStatCard(
        'Public Hazards',
        hazardCount,
        const Color(0xFFA855F7),
        Icons.warning_amber,
      ),
    ];

    final metricCards = [
      _metricIndicator(
        'Total reports',
        '${incidents.length}',
        'All categories',
      ),
      _metricIndicator(
        'Awaiting verification',
        '$pendingCount',
        'Status: Pending',
      ),
      _metricIndicator(
        'In response',
        '$inResponseCount',
        'Verified to in progress',
      ),
      _metricIndicator(
        'Resolution rate',
        '${((resolvedCount / (incidents.isEmpty ? 1 : incidents.length)) * 100).toStringAsFixed(1)}%',
        '$resolvedCount of ${incidents.length} resolved',
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 720;
        return SingleChildScrollView(
          child: Column(
            children: [
              if (isNarrow) ...[
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: statCards[0]),
                      const SizedBox(width: 12),
                      Expanded(child: statCards[1]),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: statCards[2]),
                      const SizedBox(width: 12),
                      Expanded(child: statCards[3]),
                    ],
                  ),
                ),
              ] else
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < statCards.length; i++) ...[
                        if (i > 0) const SizedBox(width: 14),
                        Expanded(child: statCards[i]),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 20),
              Container(
                padding: EdgeInsets.all(isNarrow ? 18 : 24),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFFFF),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.speed_rounded,
                          color: Color(0xFF0066FF),
                          size: 22,
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Response overview',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (isNarrow) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: metricCards[0]),
                          const SizedBox(width: 12),
                          Expanded(child: metricCards[1]),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: metricCards[2]),
                          const SizedBox(width: 12),
                          Expanded(child: metricCards[3]),
                        ],
                      ),
                    ] else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < metricCards.length; i++) ...[
                            if (i > 0) const SizedBox(width: 14),
                            Expanded(child: metricCards[i]),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _analyticStatCard(
    String title,
    int count,
    Color color,
    IconData icon,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 24),
              const Spacer(),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricIndicator(String label, String value, String subtext) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Color(0xFF475569), fontSize: 13),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            color: Color(0xFF0066FF),
            fontWeight: FontWeight.w800,
            fontSize: 20,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtext,
          style: const TextStyle(color: Color(0xFF475569), fontSize: 12.5),
        ),
      ],
    );
  }

  Widget _buildAdvisoriesTab(List<dynamic> advisories) {
    final isBroadcasting = context.watch<AdvisoryProvider>().isBroadcasting;

    final composerCard = Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Compose an advisory',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: Color(0xFF0066FF),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _advisoryTitleController,
                    decoration: const InputDecoration(
                      labelText: 'Advisory Headline',
                      hintText: 'e.g. Gale Warning for Coastal Barangays',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _advisorySeverity,
                          isExpanded: true,
                          dropdownColor: const Color(0xFFFFFFFF),
                          decoration: const InputDecoration(
                            labelText: 'Severity Level',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Warning',
                              child: Text('Warning (Urgent Red)'),
                            ),
                            DropdownMenuItem(
                              value: 'Watch',
                              child: Text('Watch (Amber Alert)'),
                            ),
                            DropdownMenuItem(
                              value: 'Advisory',
                              child: Text('Advisory (Informational Blue)'),
                            ),
                          ],
                          onChanged: (val) {
                          if (val != null) {
                            setState(() => _advisorySeverity = val);
                          }
                        },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _targetDistrict,
                          isExpanded: true,
                          dropdownColor: const Color(0xFFFFFFFF),
                          decoration: const InputDecoration(
                            labelText: 'Target Area',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'ALL',
                              child: Text('All Iloilo City'),
                            ),
                            DropdownMenuItem(
                              value: 'City Proper',
                              child: Text('City Proper'),
                            ),
                            DropdownMenuItem(
                              value: 'Jaro',
                              child: Text('Jaro District'),
                            ),
                            DropdownMenuItem(
                              value: 'Mandurriao',
                              child: Text('Mandurriao District'),
                            ),
                            DropdownMenuItem(
                              value: 'Molo',
                              child: Text('Molo District'),
                            ),
                            DropdownMenuItem(
                              value: 'Arevalo & Coastal',
                              child: Text('Arevalo Coastal'),
                            ),
                            DropdownMenuItem(
                              value: 'Lapuz',
                              child: Text('Lapuz District'),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _targetDistrict = val);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _advisoryContentController,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Advisory Content & Instructions for Citizens',
                      alignLabelWithHint: true,
                      hintText: 'State safety guidelines, evacuation centers, hotlines...',
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: isBroadcasting ? null : _broadcastAdvisory,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0066FF),
                      ),
                      icon: const Icon(Icons.broadcast_on_personal_rounded),
                      label: Text(
                        isBroadcasting
                            ? 'Publishing…'
                            : 'Publish advisory',
                      ),
                    ),
                  ),
                ],
              ),
            );

    final publishedCard = Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Published advisories',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: Color(0xFF0066FF),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: advisories.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final adv = advisories[index];
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFFFF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: adv.severityColor.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: adv.severityColor,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    adv.severity.toUpperCase(),
                                    style: const TextStyle(
                                      color: Color(0xFFFFFFFF),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    adv.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              adv.content,
                              style: const TextStyle(
                                color: Color(0xFF475569),
                                fontSize: 12,
                              ),
                              maxLines: 2,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Issued by ${adv.authorName}',
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 820) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                composerCard,
                const SizedBox(height: 16),
                publishedCard,
              ],
            ),
          );
        }
        return SingleChildScrollView(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: composerCard),
              const SizedBox(width: 16),
              Expanded(child: publishedCard),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPersonnelTab(UserModel user) {
    final displayName = user.fullName.trim().isNotEmpty
        ? user.fullName.trim()
        : 'Administrator';
    final initial = displayName.substring(0, 1).toUpperCase();
    final roleLabel = user.role.trim().toUpperCase();
    final statusLabel = user.isActive ? 'ACTIVE' : 'INACTIVE';
    final statusColor = user.isActive
        ? const Color(0xFF047857)
        : const Color(0xFFB91C1C);
    final subtitleParts = <String>[
      if (user.department != null && user.department!.trim().isNotEmpty)
        user.department!.trim(),
      if (user.email.trim().isNotEmpty) user.email.trim(),
    ];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: const Key('admin-personnel-current-admin-card'),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Signed-in administrator',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: Color(0xFF0066FF),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: const Color(0xFF7C3AED),
                      child: Text(
                        initial,
                        style: const TextStyle(
                          color: Color(0xFFFFFFFF),
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                displayName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(
                                    0xFF7C3AED,
                                  ).withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFF7C3AED),
                                  ),
                                ),
                                child: Text(
                                  roleLabel,
                                  style: const TextStyle(
                                    color: Color(0xFF7C3AED),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  statusLabel,
                                  style: TextStyle(
                                    color: statusColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (subtitleParts.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              subtitleParts.join(' • '),
                              style: const TextStyle(
                                color: Color(0xFF475569),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            key: const Key('admin-personnel-management-notice'),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      color: Color(0xFF0066FF),
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Staff account & role management',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Staff accounts, custom roles (admin, dispatcher, agency), '
                  'canonical agency assignments, and isActive status are '
                  'managed securely via Firebase Authentication and the '
                  'administrator CLI (npm run staff:claims), rather than '
                  'client-side mock toggles.',
                  style: TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Provisioning workflow',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        '• Create or disable staff credentials in Firebase Authentication.\n'
                        '• Assign role, canonical agency, and isActive claims using npm run staff:claims.\n'
                        '• Revoke or deactivate access via the CLI to invalidate staff sessions.',
                        style: TextStyle(
                          color: Color(0xFF475569),
                          fontSize: 12.5,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
