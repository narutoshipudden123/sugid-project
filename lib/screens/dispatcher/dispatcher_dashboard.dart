import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:provider/provider.dart';
import 'package:universal_html/html.dart' as html;

import '../../config/constants.dart';
import '../../models/incident_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/incident_provider.dart';
import '../../widgets/live_map_canvas.dart';
import '../../widgets/incident_sync_banner.dart';
import '../../widgets/skeleton_loader.dart';
import '../../services/firebase_units_repository.dart';
import '../../services/js_bridge_service.dart';

typedef DispatcherMapBuilder =
    Widget Function(
      List<IncidentModel> incidents,
      IncidentModel? selectedIncident,
      ValueChanged<IncidentModel> onSelectIncident,
    );

class DispatcherDashboard extends StatefulWidget {
  const DispatcherDashboard({
    super.key,
    this.mapBuilder,
    this.initialRail = 'incidents',
  });

  @visibleForTesting
  final DispatcherMapBuilder? mapBuilder;

  @visibleForTesting
  final String initialRail;

  @visibleForTesting
  static int countActiveEmergencies(List<IncidentModel> incidents) => incidents
      .where((incident) {
        final normalized = incident.status.toLowerCase();
        return normalized != AppConstants.statusResolved.toLowerCase() &&
            normalized != AppConstants.statusRejected.toLowerCase();
      })
      .length;

  @visibleForTesting
  static Widget buildStatusTag(String status) {
    Color textColor;
    Color bgColor;
    Color borderColor;
    IconData icon;

    switch (status) {
      case AppConstants.statusPending:
        textColor = const Color(0xFFB45309);
        bgColor = const Color(0xFFFEF3C7);
        borderColor = const Color(0xFFFDE68A);
        icon = Icons.hourglass_top_rounded;
        break;
      case AppConstants.statusVerified:
        textColor = const Color(0xFF1D4ED8);
        bgColor = const Color(0xFFEFF6FF);
        borderColor = const Color(0xFFBFDBFE);
        icon = Icons.verified_user_rounded;
        break;
      case AppConstants.statusDispatched:
        textColor = const Color(0xFF4338CA);
        bgColor = const Color(0xFFEEF2FF);
        borderColor = const Color(0xFFC7D2FE);
        icon = Icons.send_rounded;
        break;
      case AppConstants.statusAcknowledged:
        textColor = const Color(0xFF0369A1);
        bgColor = const Color(0xFFE0F2FE);
        borderColor = const Color(0xFFBAE6FD);
        icon = Icons.check_circle_outline_rounded;
        break;
      case AppConstants.statusInProgress:
        textColor = const Color(0xFFC2410C);
        bgColor = const Color(0xFFFFEDD5);
        borderColor = const Color(0xFFFED7AA);
        icon = Icons.directions_run_rounded;
        break;
      case AppConstants.statusResolved:
        textColor = const Color(0xFF047857);
        bgColor = const Color(0xFFD1FAE5);
        borderColor = const Color(0xFFA7F3D0);
        icon = Icons.task_alt_rounded;
        break;
      case AppConstants.statusRejected:
        textColor = const Color(0xFFB91C1C);
        bgColor = const Color(0xFFFEE2E2);
        borderColor = const Color(0xFFFECDD3);
        icon = Icons.cancel_outlined;
        break;
      default:
        textColor = const Color(0xFF475569);
        bgColor = const Color(0xFFF1F5F9);
        borderColor = const Color(0xFFCBD5E1);
        icon = Icons.help_outline_rounded;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: textColor),
          const SizedBox(width: 4),
          Text(
            status.toUpperCase(),
            style: TextStyle(
              color: textColor,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }

  @override
  State<DispatcherDashboard> createState() => _DispatcherDashboardState();
}

class _DispatcherDashboardState extends State<DispatcherDashboard> {
  late String _selectedRail;
  String _searchQuery = '';
  String _filterCategory = 'All';
  bool _showReportModal = false;
  String _dispatcherStatus = 'Available';
  bool _hideSidebar = false;
  bool _hideRail = false;
  String _mobileTab = 'map';

  final _rejectionReasonController = TextEditingController();
  String _selectedAgency = AppConstants.canonicalAgencies.first;
  final _unitCodeController = TextEditingController(text: 'UNIT-ALPHA-1');

  List<String> get _agencies => AppConstants.canonicalAgencies;

  List<Map<String, dynamic>> _fleetUnits = [];
  List<Map<String, dynamic>> _callLogs = [];
  String _selectedAgencyFilter = 'All';
  bool _sirenAlertsEnabled = true;
  bool _radioPatchEnabled = true;
  bool _autoCenterMap = true;
  late Stream<List<Map<String, dynamic>>> _unitsStream;
  late Stream<List<Map<String, dynamic>>> _callLogsStream;
  StreamSubscription<List<Map<String, dynamic>>>? _unitsSubscription;
  StreamSubscription<List<Map<String, dynamic>>>? _callLogsSubscription;

  @override
  void initState() {
    super.initState();
    _selectedRail = widget.initialRail;
    _fleetUnits = [];
    final user = context.read<AuthProvider>().currentUser;
    if (user != null && user.isActive && user.isDispatcher) {
      _initializeFirebaseUnits();
      _initializeFirebaseCallLogs();
    }
  }

  void _initializeFirebaseUnits() {
    final unitsRepo = context.read<FirebaseUnitsRepository>();
    _unitsStream = unitsRepo.watchUnits();
    _unitsSubscription = _unitsStream.listen(
      (units) {
        if (!mounted) return;
        setState(() {
          _fleetUnits = units.map((u) {
            final iconCodePoint = u['iconCodePoint'] as int?;
            final iconFontFamily = u['iconFontFamily'] as String?;
            final iconFontPackage = u['iconFontPackage'] as String?;
            final icon = _iconFromStoredData(
              codePoint: iconCodePoint,
              fontFamily: iconFontFamily,
              fontPackage: iconFontPackage,
            );
            return {
              'id': u['id'] as String,
              'name': u['name'] as String,
              'type': u['type'] as String,
              'agency': u['agency'] as String,
              'status': u['status'] as String,
              'location': u['location'] as String,
              'assignedTo': u['assignedTo'] as String? ?? 'None',
              'crew': u['crew'] as String,
              'icon': icon,
              'color': Color(u['colorValue'] as int),
            };
          }).toList();
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        setState(() {
          _fleetUnits = [];
        });
      },
    );
  }

        static IconData _iconFromStoredData({
          int? codePoint,
          String? fontFamily,
          String? fontPackage,
        }) {
          if (codePoint != null) {
            switch (codePoint) {
              case 57549:
                return Icons.medical_services_rounded;
              case 58566:
                return Icons.local_fire_department_rounded;
              case 58557:
                return Icons.local_police_rounded;
              case 59091:
                return Icons.health_and_safety_rounded;
              case 57745:
                return Icons.bolt_rounded;
              case 57934:
                return Icons.add_box_rounded;
              case 58254:
                return Icons.directions_car_rounded;
            }
          }
          return Icons.directions_car_rounded;
        }

  void _initializeFirebaseCallLogs() {
    final unitsRepo = context.read<FirebaseUnitsRepository>();
    _callLogsStream = unitsRepo.watchCallLogs();
    _callLogsSubscription = _callLogsStream.listen(
      (logs) {
        if (!mounted) return;
        setState(() {
          _callLogs = logs;
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        setState(() {
          _callLogs = [];
        });
      },
    );
  }

  @override
  void dispose() {
    unawaited(_unitsSubscription?.cancel());
    unawaited(_callLogsSubscription?.cancel());
    _rejectionReasonController.dispose();
    _unitCodeController.dispose();
    super.dispose();
  }

  Future<bool> _runIncidentAction(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
      return true;
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('The incident update failed: $error'),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    if (user == null || !user.isActive || !user.isDispatcher) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(title: const Text('Dispatcher access unavailable')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Sign in with an authorized dispatcher account to access dispatch operations.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final incidentProvider = context.watch<IncidentProvider>();
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 1024;
    final isMobile = screenWidth < 900;

    final allIncidents = incidentProvider.allIncidents;
    final filteredIncidents = allIncidents.where((inc) {
      final matchesSearch =
          inc.category.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          inc.description.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          inc.barangay.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          inc.id.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchesCat =
          _filterCategory == 'All' || inc.category == _filterCategory;
      return matchesSearch && matchesCat;
    }).toList();

    final selectedIncident =
        incidentProvider.selectedIncident ??
        (filteredIncidents.isNotEmpty ? filteredIncidents.first : null);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Column(
        children: [
          _buildCadHeader(context, auth, allIncidents.length, isMobile),
          const IncidentSyncBanner(),

          Expanded(
            child: Row(
              children: [
                if (!_hideRail &&
                    (!isMobile ||
                        _selectedRail != 'incidents' ||
                        _mobileTab != 'queue'))
                  _buildVerticalRail(),

                if (_selectedRail == 'incidents') ...[
                  if (isMobile) ...[
                    if (_mobileTab == 'queue')
                      Expanded(
                        child: _buildIncidentSidebar(
                          context,
                          incidentProvider,
                          filteredIncidents,
                          selectedIncident,
                          isMobile: true,
                        ),
                      )
                    else
                      Expanded(
                        child: _buildMapArea(
                          context,
                          allIncidents,
                          filteredIncidents,
                          selectedIncident,
                          auth,
                          incidentProvider,
                          isDesktop: false,
                          isMobile: true,
                        ),
                      ),
                  ] else ...[
                    if (!_hideSidebar)
                      SizedBox(
                        width: isDesktop ? 340 : 280,
                        child: _buildIncidentSidebar(
                          context,
                          incidentProvider,
                          filteredIncidents,
                          selectedIncident,
                          isMobile: false,
                        ),
                      ),

                    Expanded(
                      child: _buildMapArea(
                        context,
                        allIncidents,
                        filteredIncidents,
                        selectedIncident,
                        auth,
                        incidentProvider,
                        isDesktop: isDesktop,
                        isMobile: false,
                      ),
                    ),
                  ],
                ] else if (_selectedRail == 'calls')
                  Expanded(
                    child: _buildCallsWorkspace(context, incidentProvider),
                  )
                else if (_selectedRail == 'units')
                  Expanded(
                    child: _buildUnitsWorkspace(context, incidentProvider),
                  )
                else if (_selectedRail == 'reports')
                  Expanded(
                    child: _buildAnalyticsWorkspace(context, incidentProvider),
                  )
                else if (_selectedRail == 'settings')
                  Expanded(child: _buildSettingsWorkspace(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMapArea(
    BuildContext context,
    List<IncidentModel> allIncidents,
    List<IncidentModel> filteredIncidents,
    IncidentModel? selectedIncident,
    AuthProvider auth,
    IncidentProvider incidentProvider, {
    required bool isDesktop,
    required bool isMobile,
  }) {
    return Stack(
      children: [
        Positioned.fill(
          child:
              widget.mapBuilder?.call(allIncidents, selectedIncident, (inc) {
                incidentProvider.selectIncident(inc);
                setState(() => _showReportModal = true);
              }) ??
              LiveMapCanvas(
                incidents: allIncidents,
                selectedIncident: selectedIncident,
                onSelectIncident: (inc) {
                  incidentProvider.selectIncident(inc);
                  setState(() => _showReportModal = true);
                },
              ),
        ),

        if (_hideSidebar || isMobile)
          Positioned(
            top: 60,
            left: 16,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: () => setState(() {
                  _hideSidebar = false;
                  if (isMobile) _mobileTab = 'queue';
                }),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.view_list_rounded,
                        size: 16,
                        color: Color(0xFF0D6EFD),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Queue (${filteredIncidents.length})',
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        if (_hideRail)
          Positioned(
            top: 16,
            left: (_hideSidebar || isMobile) ? 140 : 16,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: () => setState(() => _hideRail = false),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.menu_rounded,
                        size: 16,
                        color: Color(0xFF0D6EFD),
                      ),
                      SizedBox(width: 4),
                      Text(
                        'CAD Rail',
                        style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        if (_showReportModal && selectedIncident != null)
          Positioned(
            top: isMobile ? 8 : 16,
            right: isMobile ? 8 : 16,
            bottom: isMobile ? 8 : 16,
            left: isMobile ? 8 : null,
            width: isMobile ? null : (isDesktop ? 480 : 420),
            child: _buildFloatingIncidentReportWindow(
              context,
              selectedIncident,
              auth,
              incidentProvider,
            ),
          ),
      ],
    );
  }

  Widget _buildCadHeader(
    BuildContext context,
    AuthProvider auth,
    int totalIncidents,
    bool isMobile,
  ) {
    final dispatcherName =
        auth.currentUser?.fullName ?? 'Dispatcher Dan Ramirez';
    final width = MediaQuery.sizeOf(context).width;

    return Container(
      height: 56,
      padding: EdgeInsets.symmetric(horizontal: width < 420 ? 8 : 16),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFFFF),
        border: Border(
          bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1.5),
        ),
      ),
      child: Row(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFFFF),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.asset(
                    'assets/images/logo.png',
                    width: 20,
                    height: 20,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                width < 400 ? 'CAD' : 'SUGID CAD',
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  letterSpacing: 1.5,
                ),
              ),
              if (width >= 1050) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'ILOILO CDRRMO',
                    style: TextStyle(
                      color: Color(0xFF0066FF),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(width: 16),

          if (isMobile) ...[
            Container(
              height: 32,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () => setState(() {
                      _mobileTab = 'map';
                      _selectedRail = 'incidents';
                    }),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color:
                            _mobileTab == 'map' && _selectedRail == 'incidents'
                            ? const Color(0xFFFFFFFF)
                            : const Color(0x00000000),
                        borderRadius: BorderRadius.circular(6),
                        boxShadow:
                            _mobileTab == 'map' && _selectedRail == 'incidents'
                            ? const [
                                BoxShadow(
                                  color: Color(0x14000000),
                                  blurRadius: 4,
                                ),
                              ]
                            : null,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.map_rounded,
                            size: 14,
                            color: Color(0xFF0D6EFD),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Map',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => setState(() {
                      _mobileTab = 'queue';
                      _selectedRail = 'incidents';
                    }),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color:
                            _mobileTab == 'queue' &&
                                _selectedRail == 'incidents'
                            ? const Color(0xFFFFFFFF)
                            : const Color(0x00000000),
                        borderRadius: BorderRadius.circular(6),
                        boxShadow:
                            _mobileTab == 'queue' &&
                                _selectedRail == 'incidents'
                            ? const [
                                BoxShadow(
                                  color: Color(0x14000000),
                                  blurRadius: 4,
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.view_list_rounded,
                            size: 14,
                            color: Color(0xFF0D6EFD),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Queue ($totalIncidents)',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            Tooltip(
              message: _hideSidebar
                  ? 'Show Incident Queue'
                  : 'Hide Sidebar (Full Map)',
              child: IconButton(
                icon: Icon(
                  _hideSidebar
                      ? Icons.view_sidebar_outlined
                      : Icons.view_sidebar_rounded,
                  color: _hideSidebar
                      ? const Color(0xFF0D6EFD)
                      : const Color(0xFF64748B),
                  size: 20,
                ),
                onPressed: () => setState(() => _hideSidebar = !_hideSidebar),
              ),
            ),
            Tooltip(
              message: _hideRail ? 'Show Left CAD Menu' : 'Hide Left CAD Menu',
              child: IconButton(
                icon: Icon(
                  _hideRail ? Icons.menu_open_rounded : Icons.menu_rounded,
                  color: _hideRail
                      ? const Color(0xFF0D6EFD)
                      : const Color(0xFF64748B),
                  size: 20,
                ),
                onPressed: () => setState(() => _hideRail = !_hideRail),
              ),
            ),
          ],

          const Spacer(),

          if (width >= 1120) ...[
            Row(
              children: [
                const Icon(
                  Icons.phone_in_talk,
                  color: Color(0xFF0284C7),
                  size: 16,
                ),
                const SizedBox(width: 6),
                const Text(
                  '+63 33 333 1111 / 911',
                  style: TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 16),
                Container(width: 1, height: 20, color: const Color(0xFFCBD5E1)),
                const SizedBox(width: 16),
              ],
            ),
          ],

          if (width >= 600) ...[
            InkWell(
              onTap: () {
                setState(() {
                  if (_dispatcherStatus == 'Available') {
                    _dispatcherStatus = 'Busy';
                  } else if (_dispatcherStatus == 'Busy') {
                    _dispatcherStatus = 'Break';
                  } else {
                    _dispatcherStatus = 'Available';
                  }
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Duty Status changed to: $_dispatcherStatus'),
                    duration: const Duration(seconds: 2),
                    backgroundColor: _dispatcherStatus == 'Available'
                        ? const Color(0xFF10B981)
                        : (_dispatcherStatus == 'Busy'
                              ? const Color(0xFFEF4444)
                              : const Color(0xFFF59E0B)),
                  ),
                );
              },
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: _dispatcherStatus == 'Available'
                      ? const Color(0xFFECFDF5)
                      : (_dispatcherStatus == 'Busy'
                            ? const Color(0xFFFEF2F2)
                            : const Color(0xFFFFFBEB)),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _dispatcherStatus == 'Available'
                        ? const Color(0xFF10B981)
                        : (_dispatcherStatus == 'Busy'
                              ? const Color(0xFFEF4444)
                              : const Color(0xFFF59E0B)),
                    width: 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.circle,
                      color: _dispatcherStatus == 'Available'
                          ? const Color(0xFF10B981)
                          : (_dispatcherStatus == 'Busy'
                                ? const Color(0xFFEF4444)
                                : const Color(0xFFF59E0B)),
                      size: 8,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _dispatcherStatus,
                      style: TextStyle(
                        color: _dispatcherStatus == 'Available'
                            ? const Color(0xFF065F46)
                            : (_dispatcherStatus == 'Busy'
                                  ? const Color(0xFF991B1B)
                                  : const Color(0xFF92400E)),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],

          CircleAvatar(
            radius: 14,
            backgroundColor: const Color(0xFF0066FF),
            child: Text(
              dispatcherName.substring(0, 1),
              style: const TextStyle(
                color: Color(0xFFFFFFFF),
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ),
          if (width >= 1000) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 170),
              child: Text(
                dispatcherName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(width: 10),

          IconButton(
            icon: const Icon(
              Icons.logout_rounded,
              color: Color(0xFFDC2626),
              size: 18,
            ),
            tooltip: 'Sign Out of Dispatcher CAD',
            onPressed: () async {
              try {
                await auth.logout();
                if (context.mounted) {
                  Navigator.of(context)
                      .pushNamedAndRemoveUntil('/login', (route) => false);
                }
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Could not sign out: $e'),
                    backgroundColor: const Color(0xFFEF4444),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildVerticalRail() {
    return Container(
      width: 48,
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _hideRail = true),
            child: Container(
              height: 32,
              alignment: Alignment.center,
              child: const Icon(
                Icons.chevron_left_rounded,
                size: 18,
                color: Color(0xFF94A3B8),
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          const SizedBox(height: 6),
          _railIcon(Icons.phone_rounded, 'calls', 'Emergency Calls'),
          _railIcon(Icons.view_list_rounded, 'incidents', 'Incident Queue'),
          _railIcon(
            Icons.directions_car_rounded,
            'units',
            'Units & Responders',
          ),
          _railIcon(Icons.analytics_outlined, 'reports', 'Analytics & Logs'),
          const Spacer(),
          _railIcon(Icons.settings_outlined, 'settings', 'Settings'),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _railIcon(IconData icon, String key, String tooltip) {
    final isSelected = _selectedRail == key;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: () => setState(() => _selectedRail = key),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF0D6EFD) : const Color(0x00000000),
            border: isSelected
                ? const Border(left: BorderSide(color: Color(0xFFFFFFFF), width: 3))
                : null,
          ),
          child: Icon(
            icon,
            color: isSelected ? const Color(0xFFFFFFFF) : const Color(0xFF94A3B8),
            size: 20,
          ),
        ),
      ),
    );
  }

  Widget _buildIncidentSidebar(
    BuildContext context,
    IncidentProvider provider,
    List<IncidentModel> incidents,
    IncidentModel? selectedIncident, {
    bool isMobile = false,
  }) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFFFFFF),
        border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 13,
                        color: Color(0xFF64748B),
                      ),
                      tooltip: 'Hide Sidebar (Full Map)',
                      onPressed: () => setState(() {
                        _hideSidebar = true;
                        if (isMobile) _mobileTab = 'map';
                      }),
                    ),
                    Expanded(
                      child: Text(
                        'Queue: ${incidents.length}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF10B981)
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.fiber_manual_record,
                            color: Color(0xFF10B981),
                            size: 8,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'LIVE CAD FEED',
                            style: TextStyle(
                              color: Color(0xFF059669),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                TextField(
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 12,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Search queue...',
                    hintStyle: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 12,
                    ),
                    prefixIcon: const Icon(
                      Icons.search,
                      size: 16,
                      color: Color(0xFF64748B),
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['All', 'Fire', 'Flood', 'Accident', 'Hazard']
                        .map((cat) {
                          final isSelected = _filterCategory == cat;
                          return Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: InkWell(
                              onTap: () =>
                                  setState(() => _filterCategory = cat),
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  cat,
                                  style: TextStyle(
                                    color: isSelected
                                        ? const Color(0xFFFFFFFF)
                                        : const Color(0xFF475569),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          );
                        })
                        .toList(),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: provider.usesFirebase &&
                    !provider.hasLoadedIncidents &&
                    incidents.isEmpty
                ? const IncidentCardSkeletonList(
                    itemCount: 5,
                    compact: true,
                    shrinkWrap: false,
                    padding: EdgeInsets.all(12),
                  )
                : ListView.separated(
              itemCount: incidents.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
              itemBuilder: (context, idx) {
                final inc = incidents[idx];
                final isSelected = selectedIncident?.id == inc.id;
                final isHigh = inc.isHighPriority;

                return InkWell(
                  onTap: () {
                    provider.selectIncident(inc);
                    setState(() {
                      _showReportModal = true;
                      if (MediaQuery.of(context).size.width < 900) {
                        _mobileTab = 'map';
                      }
                    });
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: isHigh
                          ? (isSelected
                                ? const Color(0xFFFEE2E2)
                                : const Color(0xFFFFF1F2))
                          : (isSelected
                                ? const Color(0xFFEFF6FF)
                                : const Color(0xFFFFFFFF)),
                      border: Border(
                        left: BorderSide(
                          color: isHigh
                              ? const Color(0xFFDC2626)
                              : (isSelected
                                    ? const Color(0xFF0284C7)
                                    : const Color(0x00000000)),
                          width: isHigh ? 5.0 : (isSelected ? 3.5 : 0),
                        ),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isHigh
                                ? const Color(0xFFDC2626)
                                      .withValues(alpha: 0.15)
                                : inc.categoryColor.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                            border: isHigh
                                ? Border.all(
                                    color: const Color(0xFFDC2626),
                                    width: 1.5,
                                  )
                                : null,
                          ),
                          child: Icon(
                            inc.categoryIcon,
                            color: isHigh
                                ? const Color(0xFFDC2626)
                                : inc.categoryColor,
                            size: 17,
                          ),
                        ),
                        const SizedBox(width: 10),

                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${inc.category.toUpperCase()} — ${inc.barangay.toUpperCase()}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isHigh
                                            ? const Color(0xFF991B1B)
                                            : const Color(0xFF0F172A),
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  if (isHigh)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFDC2626),
                                        borderRadius: BorderRadius.circular(4),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0x40DC2626),
                                            blurRadius: 4,
                                            offset: Offset(0, 1),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.warning_amber_rounded,
                                            color: Color(0xFFFFFFFF),
                                            size: 10,
                                          ),
                                          const SizedBox(width: 3),
                                          Text(
                                            inc.priority.toUpperCase(),
                                            style: const TextStyle(
                                              color: Color(0xFFFFFFFF),
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: 0.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: const Color(0xFFE2E8F0),
                                        ),
                                      ),
                                      child: const Text(
                                        'STANDARD',
                                        style: TextStyle(
                                          color: Color(0xFF64748B),
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 3),

                              Text(
                                inc.address ?? inc.barangay,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF475569),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 3),

                              Text(
                                inc.description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 6),

                              Row(
                                children: [
                                  _buildStatusTag(inc.status),
                                  if (inc.coReporters.isNotEmpty) ...[
                                    const SizedBox(width: 5),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981)
                                            .withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: const Color(0xFF10B981)
                                              .withValues(alpha: 0.5),
                                        ),
                                      ),
                                      child: Text(
                                        '${inc.totalReporters} Reports',
                                        style: const TextStyle(
                                          color: Color(0xFF059669),
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                  const Spacer(),
                                  Text(
                                    _formatTime(inc.createdAt),
                                    style: const TextStyle(
                                      color: Color(0xFF64748B),
                                      fontSize: 10.5,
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingIncidentReportWindow(
    BuildContext context,
    IncidentModel inc,
    AuthProvider auth,
    IncidentProvider provider,
  ) {
    final dispatcherName = auth.currentUser?.fullName ?? 'Officer Dan Ramirez';
    final isHigh = inc.isHighPriority;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x42000000),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
        border: Border.all(
          color: isHigh ? const Color(0xFFDC2626) : const Color(0xFFCBD5E1),
          width: isHigh ? 2.0 : 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isHigh)
            Container(
              color: const Color(0xFFDC2626),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              child: const Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFFFFFFF),
                    size: 14,
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'CRITICAL DISPATCH PRIORITY — IMMEDIATE ACTION REQUIRED',
                      style: TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontWeight: FontWeight.w900,
                        fontSize: 10.5,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: const Color(0xFFF8FAFC),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '#${inc.id}',
                            style: const TextStyle(
                              color: Color(0xFF0F172A),
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                            ),
                          ),
                          _buildStatusTag(inc.status),
                          if (isHigh)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDC2626),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    color: Color(0xFFFFFFFF),
                                    size: 10,
                                  ),
                                  SizedBox(width: 3),
                                  Text(
                                    'HIGH',
                                    style: TextStyle(
                                      color: Color(0xFFFFFFFF),
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: const Text(
                                'STANDARD',
                                style: TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Reported: ${_formatDate(inc.createdAt)} • ${inc.barangay}',
                        key: const Key('dispatcher-incident-reported-time'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        inc.incidentTime != null
                            ? 'Occurred: ${_formatDate(inc.incidentTime!)}'
                            : 'Incident occurrence time unavailable',
                        key: const Key('dispatcher-incident-occurred-time'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF475569),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                IconButton(
                  icon: const Icon(
                    Icons.close,
                    color: Color(0xFF64748B),
                    size: 18,
                  ),
                  tooltip: 'Close Details (Keep Map Active)',
                  onPressed: () => setState(() => _showReportModal = false),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSectionHeader('Incident Situation Report'),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isHigh
                          ? const Color(0xFFFFF1F2)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isHigh
                            ? const Color(0xFFFECDD3)
                            : const Color(0xFFE2E8F0),
                        width: isHigh ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              inc.categoryIcon,
                              color: isHigh
                                  ? const Color(0xFFDC2626)
                                  : inc.categoryColor,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${inc.category.toUpperCase()} EMERGENCY',
                              style: TextStyle(
                                color: isHigh
                                    ? const Color(0xFF991B1B)
                                    : const Color(0xFF0F172A),
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _formatTime(inc.createdAt),
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          inc.description,
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            height: 1.45,
                          ),
                        ),
                        if (inc.photoUrl != null) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Stack(
                              children: [
                                Image.network(
                                  inc.photoUrl!,
                                  height: 140,
                                  width: double.infinity,
                                  fit: BoxFit.cover,
                                  loadingBuilder:
                                      (context, child, loadingProgress) {
                                        if (loadingProgress == null) {
                                          return child;
                                        }
                                        return const PhotoSkeleton(
                                          height: 140,
                                          label: 'Loading scene evidence...',
                                          borderRadius: BorderRadius.all(
                                            Radius.circular(8),
                                          ),
                                        );
                                      },
                                  errorBuilder: (context, error, stackTrace) =>
                                      const SizedBox.shrink(),
                                ),
                                Positioned(
                                  bottom: 6,
                                  left: 6,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xDD000000),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(
                                          Icons.shield_outlined,
                                          color: Color(0xFF4ADE80),
                                          size: 11,
                                        ),
                                        SizedBox(width: 3),
                                        Text(
                                          'Scene Evidence (Max 5MB Policy Verified)',
                                          style: TextStyle(
                                            color: Color(0xFFFFFFFF),
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  _buildSectionHeader('Location & Coordinates'),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.location_on_rounded,
                              color: Color(0xFFDC2626),
                              size: 17,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                inc.barangay,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => JsBridgeService.openGoogleMaps(
                                inc.latitude,
                                inc.longitude,
                              ),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFBFDBFE),
                                  ),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(
                                      Icons.open_in_new_rounded,
                                      size: 12,
                                      color: Color(0xFF0D6EFD),
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'Google Maps',
                                      style: TextStyle(
                                        color: Color(0xFF0D6EFD),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (inc.address != null &&
                            inc.address != inc.barangay) ...[
                          const SizedBox(height: 5),
                          Text(
                            'Address / Landmark: ${inc.address!}',
                            style: const TextStyle(
                              color: Color(0xFF334155),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                        const SizedBox(height: 5),
                        Text(
                          'GPS Coordinates: ${inc.latitude.toStringAsFixed(4)}° N, ${inc.longitude.toStringAsFixed(4)}° E',
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 11,
                            fontFamily: 'Roboto',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  _buildSectionHeader('Assigned Responding Agency'),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: inc.assignedAgency != null
                            ? const Color(0xFFC7D2FE)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: inc.assignedAgency != null
                                ? const Color(0xFF6366F1)
                                      .withValues(alpha: 0.15)
                                : const Color(0xFFE2E8F0),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.directions_car_filled_rounded,
                            color: inc.assignedAgency != null
                                ? const Color(0xFF6366F1)
                                : const Color(0xFF64748B),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                inc.assignedAgency ??
                                    'Awaiting Agency Assignment',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: inc.assignedAgency != null
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                inc.assignedResponderId != null
                                    ? 'Assigned Unit: ${inc.assignedResponderId} • Status: ${inc.status}'
                                    : 'Awaiting dispatcher unit assignment in the action bar below.',
                                style: const TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  _buildSectionHeader('Caller & Corroborating Citizens'),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.person_rounded,
                              size: 16,
                              color: Color(0xFF0D6EFD),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 2,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    inc.reporterName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                  Text(
                                    inc.reporterPhone,
                                    style: const TextStyle(
                                      color: Color(0xFF64748B),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD1FAE5),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'SMS Verified',
                                style: TextStyle(
                                  color: Color(0xFF047857),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (inc.coReporters.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          const Divider(height: 1, color: Color(0xFFE2E8F0)),
                          const SizedBox(height: 8),
                          Text(
                            'Linked Corroborating Reports (${inc.coReporters.length})',
                            style: const TextStyle(
                              color: Color(0xFF0284C7),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ...inc.coReporters.map(
                            (cor) => Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.phone_in_talk_rounded,
                                    size: 12,
                                    color: Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${cor.reporterName} (${cor.reporterPhone})',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: Color(0xFF334155),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    _formatTime(cor.reportedAt),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Color(0xFF94A3B8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  _buildSectionHeader('Lifecycle Audit Trail'),
                  const SizedBox(height: 6),
                  if (inc.statusHistory.isNotEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        children: inc.statusHistory.map((item) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: Color(0xFF10B981),
                                  size: 15,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  item.changedByName,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 11.5,
                                                    color: Color(0xFF0F172A),
                                                  ),
                                                ),
                                                _buildStatusTag(item.status),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            _formatTime(item.timestamp),
                                            style: const TextStyle(
                                              color: Color(0xFF64748B),
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (item.note != null &&
                                          item.note!.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          item.note!,
                                          style: const TextStyle(
                                            color: Color(0xFF475569),
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        vertical: 20,
                        horizontal: 16,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.history_toggle_off_rounded,
                            color: Color(0xFF94A3B8),
                            size: 28,
                          ),
                          SizedBox(height: 6),
                          Text(
                            'No lifecycle events recorded yet',
                            style: TextStyle(
                              color: Color(0xFF475569),
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Status transitions, agency dispatches, and notes will automatically appear here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: const BoxDecoration(
              color: Color(0xFFF1F5F9),
              border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Row(
              children: [
                if (inc.status == AppConstants.statusPending) ...[
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _showVerifyModal(
                        context,
                        inc,
                        dispatcherName,
                        provider,
                      ),
                      icon: const Icon(Icons.verified_user_rounded, size: 16),
                      label: const Text(
                        'Verify Incident & Set Priority',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0D6EFD),
                        foregroundColor: const Color(0xFFFFFFFF),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _showRejectModal(
                      context,
                      inc,
                      dispatcherName,
                      provider,
                    ),
                    icon: const Icon(Icons.cancel_outlined, size: 15),
                    label: const Text(
                      'Reject',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFDC2626)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ]
                else if (inc.status == AppConstants.statusVerified) ...[
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _showDispatchModal(
                        context,
                        inc,
                        dispatcherName,
                        provider,
                      ),
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: const Text(
                        'Set Priority & Assign Agency',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6366F1),
                        foregroundColor: const Color(0xFFFFFFFF),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                  if (!provider.usesFirebase) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _showMergeDuplicateModal(
                        context,
                        inc,
                        dispatcherName,
                        provider,
                      ),
                      icon: const Icon(Icons.merge_type_rounded, size: 15),
                      label: const Text(
                        'Link',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0284C7),
                        side: const BorderSide(color: Color(0xFF0284C7)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                ]
                else if (inc.status == AppConstants.statusDispatched) ...[
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFED7AA)),
                      ),
                      child: const Text(
                        'Awaiting agency acknowledgement',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF9A3412),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _showDispatchModal(
                      context,
                      inc,
                      dispatcherName,
                      provider,
                    ),
                    icon: const Icon(Icons.edit_note_rounded, size: 15),
                    label: const Text(
                      'Reassign',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF64748B),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ] else if (inc.status == AppConstants.statusAcknowledged) ...[
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: const Text(
                        'Agency acknowledged — waiting for response to start',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF075985),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ]
                else if (inc.status == AppConstants.statusInProgress) ...[
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFED7AA)),
                      ),
                      child: const Text(
                        'Agency response in progress — live updates enabled',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF9A3412),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ]
                else if (inc.status == AppConstants.statusResolved) ...[
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD1FAE5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.task_alt_rounded,
                            color: Color(0xFF047857),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Incident Details: Resolved & Logged',
                              style: TextStyle(
                                color: Color(0xFF047857),
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ]
                else if (inc.status == AppConstants.statusRejected) ...[
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.cancel_rounded,
                            color: Color(0xFFB91C1C),
                            size: 18,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Incident Dismissed / Rejected as False Report',
                              style: TextStyle(
                                color: Color(0xFFB91C1C),
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ]
                else ...[
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            color: Color(0xFF475569),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Current status: ${inc.status}',
                              style: const TextStyle(
                                color: Color(0xFF475569),
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusTag(String status) =>
      DispatcherDashboard.buildStatusTag(status);

  Widget _buildSectionHeader(String title) {
    return Text(
      title.toUpperCase(),
      style: const TextStyle(
        color: Color(0xFF64748B),
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
      ),
    );
  }

  void _showVerifyModal(
    BuildContext context,
    IncidentModel inc,
    String dispatcherName,
    IncidentProvider provider,
  ) {
    String chosenPriority = inc.priority;
    final notesCtrl = TextEditingController(
      text:
          'Incident details and coordinates verified by emergency dispatcher.',
    );

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFFFFFFFF),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(
                Icons.verified_user_rounded,
                color: Color(0xFF0D6EFD),
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Verify Incident #${inc.id}',
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Category: ${inc.category.toUpperCase()} • Location: ${inc.barangay}',
                style: const TextStyle(
                  color: Color(0xFF475569),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Set Priority Classification:',
                style: TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setDialogState(
                        () => chosenPriority = AppConstants.priorityHigh,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: 8,
                        ),
                        decoration: BoxDecoration(
                          color: chosenPriority == AppConstants.priorityHigh
                              ? const Color(0xFFFEE2E2)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: chosenPriority == AppConstants.priorityHigh
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFE2E8F0),
                            width: chosenPriority == AppConstants.priorityHigh
                                ? 2
                                : 1,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: chosenPriority == AppConstants.priorityHigh
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF64748B),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'HIGH PRIORITY',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color:
                                    chosenPriority == AppConstants.priorityHigh
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: () => setDialogState(
                        () => chosenPriority = AppConstants.priorityStandard,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: 8,
                        ),
                        decoration: BoxDecoration(
                          color: chosenPriority == AppConstants.priorityStandard
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color:
                                chosenPriority == AppConstants.priorityStandard
                                ? const Color(0xFF0D6EFD)
                                : const Color(0xFFE2E8F0),
                            width:
                                chosenPriority == AppConstants.priorityStandard
                                ? 2
                                : 1,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.shield_outlined,
                              size: 16,
                              color:
                                  chosenPriority ==
                                      AppConstants.priorityStandard
                                  ? const Color(0xFF0D6EFD)
                                  : const Color(0xFF64748B),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'STANDARD',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color:
                                    chosenPriority ==
                                        AppConstants.priorityStandard
                                    ? const Color(0xFF0D6EFD)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Verification Notes:',
                style: TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: notesCtrl,
                maxLines: 2,
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 12),
                decoration: const InputDecoration(
                  filled: true,
                  fillColor: Color(0xFFF8FAFC),
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                final succeeded = await _runIncidentAction(
                  context,
                  () => provider.verifyIncident(
                    inc.id,
                    chosenPriority,
                    dispatcherName,
                    notes: notesCtrl.text.trim(),
                  ),
                );
                if (!succeeded || !ctx.mounted) return;
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Incident #${inc.id} Verified (Priority: $chosenPriority)',
                    ),
                    backgroundColor: const Color(0xFF0D6EFD),
                  ),
                );
              },
              icon: const Icon(Icons.check, size: 16),
              label: const Text('Confirm Verification'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D6EFD),
                foregroundColor: const Color(0xFFFFFFFF),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showDispatchModal(
    BuildContext context,
    IncidentModel inc,
    String dispatcherName,
    IncidentProvider provider,
  ) {
    String chosenPriority = inc.priority;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFFFFFFFF),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Dispatch Emergency Units to #${inc.id}',
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Priority Level:',
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setDialogState(
                        () => chosenPriority = AppConstants.priorityHigh,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: chosenPriority == AppConstants.priorityHigh
                              ? const Color(0xFFFEE2E2)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: chosenPriority == AppConstants.priorityHigh
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFCBD5E1),
                            width: chosenPriority == AppConstants.priorityHigh
                                ? 2
                                : 1,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            'HIGH PRIORITY',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: chosenPriority == AppConstants.priorityHigh
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: () => setDialogState(
                        () => chosenPriority = AppConstants.priorityStandard,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: chosenPriority == AppConstants.priorityStandard
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color:
                                chosenPriority == AppConstants.priorityStandard
                                ? const Color(0xFF0D6EFD)
                                : const Color(0xFFCBD5E1),
                            width:
                                chosenPriority == AppConstants.priorityStandard
                                ? 2
                                : 1,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            'STANDARD',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color:
                                  chosenPriority ==
                                      AppConstants.priorityStandard
                                  ? const Color(0xFF0D6EFD)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Primary Responding Agency:',
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _selectedAgency,
                dropdownColor: const Color(0xFFFFFFFF),
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
                decoration: const InputDecoration(
                  filled: true,
                  fillColor: Color(0xFFF8FAFC),
                ),
                items: _agencies
                    .map((a) => DropdownMenuItem(value: a, child: Text(a)))
                    .toList(),
                onChanged: (val) =>
                    setDialogState(() => _selectedAgency = val!),
              ),
              const SizedBox(height: 12),
              const Text(
                'Assigned Unit / Call Sign:',
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _unitCodeController,
                style: const TextStyle(color: Color(0xFF0F172A)),
                decoration: const InputDecoration(
                  filled: true,
                  fillColor: Color(0xFFF8FAFC),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final selectedAgency = _selectedAgency;
                final succeeded = await _runIncidentAction(
                  context,
                  () => provider.dispatchAgency(
                    inc.id,
                    selectedAgency,
                    _unitCodeController.text.trim(),
                    dispatcherName,
                    priority: chosenPriority,
                  ),
                );
                if (!succeeded || !ctx.mounted) return;
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Dispatched $selectedAgency to ${inc.barangay}',
                    ),
                    backgroundColor: const Color(0xFF6366F1),
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6366F1),
                foregroundColor: const Color(0xFFFFFFFF),
              ),
              child: const Text('Confirm & Transmit'),
            ),
          ],
        ),
      ),
    );
  }

  void _showRejectModal(
    BuildContext context,
    IncidentModel inc,
    String dispatcherName,
    IncidentProvider provider,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFFFFF),
        title: Text(
          'Reject Incident #${inc.id}',
          style: const TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w800,
          ),
        ),
        content: TextField(
          controller: _rejectionReasonController,
          maxLines: 2,
          style: const TextStyle(color: Color(0xFF0F172A)),
          decoration: const InputDecoration(
            hintText: 'Specify reason for rejection (e.g. Duplicate report, false alarm)...',
            filled: true,
            fillColor: Color(0xFFF8FAFC),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final reason = _rejectionReasonController.text.trim().isNotEmpty
                  ? _rejectionReasonController.text.trim()
                  : 'Report dismissed as false or duplicate report.';
              final succeeded = await _runIncidentAction(
                context,
                () => provider.rejectIncident(inc.id, reason, dispatcherName),
              );
              if (!succeeded || !ctx.mounted) return;
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: const Color(0xFFFFFFFF),
            ),
            child: const Text('Confirm Dismissal'),
          ),
        ],
      ),
    );
  }

  void _showMergeDuplicateModal(
    BuildContext context,
    IncidentModel currentInc,
    String dispatcherName,
    IncidentProvider provider,
  ) {
    final otherIncidents = provider.allIncidents
        .where(
          (inc) =>
              inc.id != currentInc.id &&
              inc.status != AppConstants.statusResolved &&
              inc.status != AppConstants.statusRejected,
        )
        .toList();

    showDialog(
      context: context,
      builder: (ctx) {
        final sameBarangayMatches = otherIncidents
            .where((i) => i.barangay == currentInc.barangay)
            .toList();

        return AlertDialog(
          backgroundColor: const Color(0xFFFFFFFF),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(
                Icons.merge_type_rounded,
                color: Color(0xFF0284C7),
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Link Duplicate Report into #${currentInc.id}',
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: const Text(
                    'When multiple citizens report the same emergency, link their duplicate submission into this primary ticket. Corroborating callers will be recorded under this incident without dispatching redundant response units.',
                    style: TextStyle(
                      color: Color(0xFF1E3A8A),
                      fontSize: 11,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (sameBarangayMatches.isNotEmpty) ...[
                  Text(
                    'Similar Reports in ${currentInc.barangay} (${sameBarangayMatches.length} detected):',
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (otherIncidents.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'No other active incidents in queue to link.',
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: otherIncidents.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (ctx, idx) {
                        final other = otherIncidents[idx];
                        final isMatch = other.barangay == currentInc.barangay;
                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isMatch
                                ? const Color(0xFFF0FDF4)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isMatch
                                  ? const Color(0xFF86EFAC)
                                  : const Color(0xFFE2E8F0),
                              width: isMatch ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                other.categoryIcon,
                                color: other.categoryColor,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          '#${other.id} • ${other.category}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        if (isMatch)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF10B981),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'SAME BARANGAY',
                                              style: TextStyle(
                                                color: Color(0xFFFFFFFF),
                                                fontSize: 8,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Reporter: ${other.reporterName} (${other.reporterPhone}) • ${other.barangay}',
                                      style: const TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 11,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      other.description,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF475569),
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (!provider.usesFirebase)
                                ElevatedButton(
                                  onPressed: () async {
                                    final succeeded = await _runIncidentAction(
                                      context,
                                      () => provider.mergeDuplicateIncident(
                                        currentInc.id,
                                        other.id,
                                        dispatcherName,
                                        mergeNote:
                                            'Corroborating caller merged from #${other.id}',
                                      ),
                                    );
                                    if (!succeeded || !ctx.mounted) return;
                                    Navigator.pop(ctx);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Successfully merged #${other.id} as co-reporter under #${currentInc.id}',
                                        ),
                                        backgroundColor: const Color(
                                          0xFF10B981,
                                        ),
                                      ),
                                    );
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0284C7),
                                    foregroundColor: const Color(0xFFFFFFFF),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    textStyle: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  child: const Text('Link Report'),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
  }

  String _formatDate(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  String _formatTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Color _getBadgeColor(String priority) {
    switch (priority.toLowerCase()) {
      case 'priority 1':
      case 'urgent':
        return const Color(0xFFEF4444);
      case 'priority 2':
      case 'high':
        return const Color(0xFFEA580C);
      case 'priority 3':
      case 'standard':
        return const Color(0xFF0284C7);
      default:
        return const Color(0xFF64748B);
    }
  }

  Widget _buildCallsWorkspace(
    BuildContext context,
    IncidentProvider incidentProvider,
  ) {
    return Container(
      color: const Color(0xFFF8FAFC),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D6EFD).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.phone_in_talk_rounded,
                  color: Color(0xFF0D6EFD),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    '911 call intake',
                    style: TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.2,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Log incoming calls and link them to incidents',
                    style: TextStyle(color: Color(0xFF475569), fontSize: 13),
                  ),
                ],
              ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: Color(0xFFB45309),
                      size: 15,
                    ),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                      'Sample call shown. Telephony is not connected.',
                      style: TextStyle(
                        color: Color(0xFF92400E),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    ),
                  ],
                ),
              ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x08000000),
                          blurRadius: 10,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFEF4444)
                                      .withValues(alpha: 0.3),
                                ),
                              ),
                              child: const Row(
                                children: [
                                  Icon(
                                    Icons.call_rounded,
                                    color: Color(0xFFEF4444),
                                    size: 14,
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'SAMPLE CALL',
                                    style: TextStyle(
                                      color: Color(0xFFDC2626),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                '01:48 elapsed',
                                style: TextStyle(
                                  color: Color(0xFF475569),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const CircleAvatar(
                                    radius: 20,
                                    backgroundColor: Color(0xFF0D6EFD),
                                    child: Icon(
                                      Icons.person,
                                      color: Color(0xFFFFFFFF),
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  const Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Juan Dela Cruz (Smart Mobile)',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Color(0xFF0F172A),
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          '+63 917 555 8901 • Mandurriao Cell Tower B-12',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Color(0xFF64748B),
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEF3C7),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'PRIORITY 1',
                                      style: TextStyle(
                                        color: Color(0xFF92400E),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              const Divider(
                                height: 1,
                                color: Color(0xFFE2E8F0),
                              ),
                              const SizedBox(height: 10),
                              const Row(
                                children: [
                                  Icon(
                                    Icons.location_on_rounded,
                                    color: Color(0xFFEF4444),
                                    size: 14,
                                  ),
                                  SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Reported Location: Brgy. Bolilao, Mandurriao, Iloilo City',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Color(0xFF334155),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        Container(
                          height: 54,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.mic_rounded,
                                color: Color(0xFF10B981),
                                size: 18,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceEvenly,
                                  children: List.generate(28, (index) {
                                    final heights = [
                                      12,
                                      24,
                                      18,
                                      36,
                                      14,
                                      28,
                                      40,
                                      20,
                                      10,
                                      32,
                                      28,
                                      16,
                                      38,
                                      22,
                                      14,
                                      30,
                                      42,
                                      26,
                                      18,
                                      34,
                                      12,
                                      22,
                                      38,
                                      16,
                                      28,
                                      14,
                                      20,
                                      10,
                                    ];
                                    return Container(
                                      width: 3,
                                      height: heights[index % heights.length]
                                          .toDouble(),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF38BDF8),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    );
                                  }),
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Text(
                                'SAMPLE AUDIO',
                                style: TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Call put on HOLD. Secondary trunk line beep active.',
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.pause_circle_outline,
                                  size: 16,
                                ),
                                label: const Text('Hold Call'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF475569),
                                  side: const BorderSide(
                                    color: Color(0xFFCBD5E1),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Patched caller voice directly to ICER Ambulance Alpha radio.',
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.radio_rounded, size: 16),
                                label: const Text('Patch to Radio'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF0284C7),
                                  side: const BorderSide(
                                    color: Color(0xFFBAE6FD),
                                  ),
                                  backgroundColor: const Color(0xFFF0F9FF),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  setState(() => _selectedRail = 'incidents');
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Call successfully linked to Incident INC-2026-101 in queue!',
                                      ),
                                      backgroundColor: Color(0xFF10B981),
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 16,
                                ),
                                label: const Text('Link to Incident'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D6EFD),
                                  foregroundColor: const Color(0xFFFFFFFF),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Tooltip(
                                message:
                                    'Call logging is unavailable while telephony is not connected.',
                                child: ElevatedButton.icon(
                                  key: const Key('dispatcher-log-call-button'),
                                  onPressed: null,
                                  icon: const Icon(Icons.add_rounded, size: 16),
                                  label: const Text(
                                    'Log Call',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    disabledBackgroundColor: const Color(
                                      0xFFE2E8F0,
                                    ),
                                    disabledForegroundColor: const Color(
                                      0xFF64748B,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          key: const Key(
                            'dispatcher-log-call-unavailable-notice',
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.phone_disabled_rounded,
                                color: Color(0xFF64748B),
                                size: 15,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Call logging is unavailable because telephony is not connected. Sample call details above are preview-only and will not be saved.',
                                  style: TextStyle(
                                    color: Color(0xFF475569),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),

                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                color: Color(0xFFDC2626),
                                size: 16,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Caller reporting rising floodwaters near alleyway. 2 elderly residents need evacuation assistance. Co-reporters already logged on this grid coordinate.',
                                  style: TextStyle(
                                    color: Color(0xFF991B1B),
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 20),

                Expanded(
                  flex: 5,
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x08000000),
                          blurRadius: 10,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Text(
                              'Call log',
                              style: TextStyle(
                                color: Color(0xFF0F172A),
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                            Spacer(),
                            Text(
                              'Newest first',
                              style: TextStyle(
                                color: Color(0xFF475569),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        Expanded(
                          child: _callLogs.isEmpty
                              ? const Center(
                                  child: Text(
                                    'No call logs recorded yet. Call logging is unavailable while telephony is not connected.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Color(0xFF94A3B8)),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: _callLogs.length,
                                  itemBuilder: (context, index) {
                                    final log = _callLogs[index];
                                    final createdAt =
                                        log['createdAt'] as Timestamp?;
                                    final time = createdAt != null
                                        ? _formatTime(createdAt.toDate())
                                        : '--:--';
                                    return _buildCallHistoryItem(
                                      log['callerName'] as String? ?? 'Unknown',
                                      log['callerPhone'] as String? ?? '',
                                      log['description'] as String? ?? '',
                                      log['category'] as String? ?? '',
                                      log['incidentId'] != null
                                          ? 'Linked to ${log['incidentId']}'
                                          : 'Logged',
                                      time,
                                      '--',
                                      _getBadgeColor(
                                        log['priority'] as String? ?? '',
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCallHistoryItem(
    String caller,
    String phone,
    String location,
    String category,
    String status,
    String time,
    String duration,
    Color badgeColor,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: badgeColor.withValues(alpha: 0.15),
            child: Icon(Icons.phone_outlined, color: badgeColor, size: 16),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      caller,
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      phone,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '$location • $category',
                  style: const TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '$time ($duration)',
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUnitsWorkspace(
    BuildContext context,
    IncidentProvider incidentProvider,
  ) {
    final filteredUnits = _fleetUnits.where((u) {
      if (_selectedAgencyFilter == 'All') return true;
      return u['agency'].toString().contains(_selectedAgencyFilter);
    }).toList();

    return Container(
      color: const Color(0xFFF8FAFC),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D6EFD).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.directions_car_rounded,
                  color: Color(0xFF0D6EFD),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Fleet and field units',
                    style: TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.2,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Units registered for ICER, BFP, ICPO and MORE Power',
                    style: TextStyle(color: Color(0xFF475569), fontSize: 13),
                  ),
                ],
              ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: () => _showAddUnitDialog(context),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add Unit'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D6EFD),
                  foregroundColor: const Color(0xFFFFFFFF),
                  elevation: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _agencyFilterChip('All Agencies', 'All'),
                const SizedBox(width: 8),
                _agencyFilterChip('ICER Ambulance', 'ICER'),
                const SizedBox(width: 8),
                _agencyFilterChip('BFP Fire Protection', 'BFP'),
                const SizedBox(width: 8),
                _agencyFilterChip('ICPO Police', 'ICPO'),
                const SizedBox(width: 8),
                _agencyFilterChip('MORE Power Squads', 'MORE'),
                const SizedBox(width: 8),
                _agencyFilterChip('Red Cross', 'Red Cross'),
                const SizedBox(width: 8),
                _agencyFilterChip('CDRRMO Heavy Rescue', 'CDRRMO'),
              ],
            ),
          ),
          const SizedBox(height: 18),

          if (filteredUnits.isEmpty)
            Expanded(child: _buildUnitsEmptyState(context))
          else
          Expanded(
            child: GridView.builder(
              itemCount: filteredUnits.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 460,
                mainAxisExtent: 220,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
              ),
              itemBuilder: (context, idx) {
                final unit = filteredUnits[idx];
                final status = unit['status'] as String;
                final statusColor = status == 'Available'
                    ? const Color(0xFF10B981)
                    : (status == 'En Route'
                          ? const Color(0xFF0284C7)
                          : (status == 'On Scene'
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF64748B)));

                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x06000000),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: (unit['color'] as Color).withValues(
                                alpha: 0.12,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              unit['icon'] as IconData,
                              color: unit['color'] as Color,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  unit['name'] as String,
                                  style: const TextStyle(
                                    color: Color(0xFF0F172A),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${unit['type']} • ${unit['id']}',
                                  style: const TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: statusColor.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.circle, color: statusColor, size: 8),
                                const SizedBox(width: 4),
                                Text(
                                  status.toUpperCase(),
                                  style: TextStyle(
                                    color: statusColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1, color: Color(0xFFF1F5F9)),
                      const SizedBox(height: 10),

                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            color: Color(0xFF94A3B8),
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              unit['location'] as String,
                              style: const TextStyle(
                                color: Color(0xFF334155),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.badge_outlined,
                            color: Color(0xFF94A3B8),
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              unit['crew'] as String,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 11,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),

                      Row(
                        children: [
                          if (unit['assignedTo'] != 'None')
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'TICKET: ${unit['assignedTo']}',
                                style: const TextStyle(
                                  color: Color(0xFF1D4ED8),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          else
                            const Text(
                              'No Active Ticket',
                              style: TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 11,
                              ),
                            ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () async {
                              final unitsRepo = context
                                  .read<FirebaseUnitsRepository>();
                              String newStatus;
                              String? newAssignedTo;
                              if (status == 'Available') {
                                newStatus = 'En Route';
                              } else if (status == 'En Route') {
                                newStatus = 'On Scene';
                              } else if (status == 'On Scene') {
                                newStatus = 'Available';
                                newAssignedTo = 'None';
                              } else {
                                newStatus = 'Available';
                                newAssignedTo = 'None';
                              }
                              try {
                                await unitsRepo.updateUnitStatus(
                                  unitId: unit['id'] as String,
                                  status: newStatus,
                                  assignedTo: newAssignedTo,
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Updated ${unit['name']} status to $newStatus',
                                      ),
                                      backgroundColor: const Color(0xFF10B981),
                                    ),
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Failed to update unit: $e',
                                      ),
                                      backgroundColor: const Color(0xFFEF4444),
                                    ),
                                  );
                                }
                              }
                            },
                            icon: const Icon(
                              Icons.swap_horiz_rounded,
                              size: 14,
                            ),
                            label: const Text(
                              'Toggle Status',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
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
          ),
        ],
      ),
    );
  }

  Widget _agencyFilterChip(String label, String code) {
    final isSelected = _selectedAgencyFilter == code;
    return InkWell(
      onTap: () => setState(() => _selectedAgencyFilter = code),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF0D6EFD) : const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF0D6EFD)
                : const Color(0xFFCBD5E1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? const Color(0xFFFFFFFF) : const Color(0xFF334155),
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildUnitsEmptyState(BuildContext context) {
    final isFiltered = _selectedAgencyFilter != 'All';
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.directions_car_outlined,
            size: 44,
            color: Color(0xFF94A3B8),
          ),
          const SizedBox(height: 12),
          Text(
            isFiltered ? 'No units for this agency' : 'No units yet',
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isFiltered
                ? 'Choose another agency, or add a unit.'
                : 'Units you add appear here for every dispatcher.',
            style: const TextStyle(color: Color(0xFF475569), fontSize: 14),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => _showAddUnitDialog(context),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add unit'),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalyticsWorkspace(
    BuildContext context,
    IncidentProvider incidentProvider,
  ) {
    final all = incidentProvider.allIncidents;
    final total = all.length;
    final resolved = all
        .where((i) => i.status.toLowerCase() == 'resolved')
        .length;
    final active = DispatcherDashboard.countActiveEmergencies(all);
    final isLoading =
        incidentProvider.usesFirebase && !incidentProvider.hasLoadedIncidents;

    return Container(
      color: const Color(0xFFF8FAFC),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isCompactHeader = width < 820;
          final isNarrowKpi = width < 820;
          final isSingleColKpi = width < 340;
          final isStackedPanels = width < 860;
          final pagePadding = width < 600 ? 14.0 : 24.0;

          final titleRow = Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D6EFD).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.analytics_rounded,
                  color: Color(0xFF0D6EFD),
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CAD OPERATIONS INTELLIGENCE & AUDIT LOGS',
                      maxLines: isCompactHeader ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFF0F172A),
                        fontSize: isCompactHeader ? 15 : 18,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Dispatcher performance metrics, district distribution & CDRRMO audit trail',
                      maxLines: isCompactHeader ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          final exportIncidentsBtn = ElevatedButton.icon(
            onPressed: () => _exportIncidentsToCSV(context, all),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text(
              'Export Incidents CSV',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0D6EFD),
              foregroundColor: const Color(0xFFFFFFFF),
              elevation: 1,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
          );

          final exportCallsBtn = ElevatedButton.icon(
            onPressed: () => _exportCallLogsToCSV(context),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text(
              'Export Call Logs CSV',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: const Color(0xFFFFFFFF),
              elevation: 1,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
          );

          final header = isCompactHeader
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    titleRow,
                    const SizedBox(height: 12),
                    if (isSingleColKpi) ...[
                      exportIncidentsBtn,
                      const SizedBox(height: 10),
                      exportCallsBtn,
                    ] else
                      Row(
                        children: [
                          Expanded(child: exportIncidentsBtn),
                          const SizedBox(width: 12),
                          Expanded(child: exportCallsBtn),
                        ],
                      ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: titleRow),
                    const SizedBox(width: 16),
                    exportIncidentsBtn,
                    const SizedBox(width: 12),
                    exportCallsBtn,
                  ],
                );

          if (isLoading) {
            return SingleChildScrollView(
              padding: EdgeInsets.all(pagePadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  header,
                  const SizedBox(height: 20),
                  const AnalyticsSkeleton(),
                ],
              ),
            );
          }

          final kpiCards = [
            _buildKpiCard(
              'Total Incidents',
              '$total',
              Icons.assignment_outlined,
              const Color(0xFF0284C7),
            ),
            _buildKpiCard(
              'Active Emergencies',
              '$active',
              Icons.warning_amber_rounded,
              const Color(0xFFEF4444),
            ),
            _buildKpiCard(
              'Resolved Incidents',
              '$resolved',
              Icons.check_circle_outline_rounded,
              const Color(0xFF10B981),
            ),
            _buildKpiCard(
              'Avg Dispatch Time',
              '2.8 min',
              Icons.timer_outlined,
              const Color(0xFFF59E0B),
            ),
          ];

          final kpiSection = isSingleColKpi
              ? Column(
                  children: [
                    for (var i = 0; i < kpiCards.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      kpiCards[i],
                    ],
                  ],
                )
              : isNarrowKpi
              ? Column(
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: kpiCards[0]),
                          const SizedBox(width: 12),
                          Expanded(child: kpiCards[1]),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: kpiCards[2]),
                          const SizedBox(width: 12),
                          Expanded(child: kpiCards[3]),
                        ],
                      ),
                    ),
                  ],
                )
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < kpiCards.length; i++) ...[
                        if (i > 0) const SizedBox(width: 16),
                        Expanded(child: kpiCards[i]),
                      ],
                    ],
                  ),
                );

          final districtCard = Container(
            width: double.infinity,
            padding: EdgeInsets.all(isStackedPanels ? 16 : 20),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'INCIDENT DISTRIBUTION BY DISTRICT',
                  style: TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                _buildDistrictBar(
                  'Mandurriao (Bolilao, Festive Walk)',
                  0.45,
                  '45% (Flood & Traffic)',
                ),
                const SizedBox(height: 12),
                _buildDistrictBar(
                  'Jaro (Plaza, Lopez Jaena)',
                  0.30,
                  '30% (Power & Flood)',
                ),
                const SizedBox(height: 12),
                _buildDistrictBar(
                  'City Proper (Gen Luna, Iznart)',
                  0.15,
                  '15% (Accidents)',
                ),
                const SizedBox(height: 12),
                _buildDistrictBar(
                  'Molo (Boulevard, Plaza)',
                  0.07,
                  '7% (Medical)',
                ),
                const SizedBox(height: 12),
                _buildDistrictBar(
                  'La Paz & Lapuz',
                  0.03,
                  '3% (Hazard)',
                ),
              ],
            ),
          );

          final auditRows = [
            _buildAuditRow(
              '14:42:10',
              'Dan Ramirez',
              'Dispatched ICER Ambulance Alpha to INC-2026-101',
              const Color(0xFF0284C7),
              compact: isStackedPanels,
            ),
            _buildAuditRow(
              '14:35:22',
              'Dan Ramirez',
              'Linked duplicate report #INC-2026-104 to #INC-2026-101',
              const Color(0xFF8B5CF6),
              compact: isStackedPanels,
            ),
            _buildAuditRow(
              '14:18:05',
              'Dan Ramirez',
              'Dispatched BFP Pumper 3 to INC-2026-103',
              const Color(0xFFEA580C),
              compact: isStackedPanels,
            ),
            _buildAuditRow(
              '13:50:40',
              'Maria Santos',
              'Incident INC-2026-102 marked Resolved',
              const Color(0xFF10B981),
              compact: isStackedPanels,
            ),
            _buildAuditRow(
              '12:30:11',
              'Admin System',
              'CDRRMO Weather Alert TCWS #1 Broadcasted',
              const Color(0xFFF59E0B),
              compact: isStackedPanels,
            ),
          ];

          if (isStackedPanels) {
            return SingleChildScrollView(
              padding: EdgeInsets.all(pagePadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  header,
                  const SizedBox(height: 16),
                  kpiSection,
                  const SizedBox(height: 16),
                  districtCard,
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'SYSTEM AUDIT & DISPATCH TRAIL',
                          style: TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ...auditRows,
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.all(pagePadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                const SizedBox(height: 20),
                kpiSection,
                const SizedBox(height: 20),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: districtCard),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 6,
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFFFF),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'SYSTEM AUDIT & DISPATCH TRAIL',
                                style: TextStyle(
                                  color: Color(0xFF0F172A),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Expanded(child: ListView(children: auditRows)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildKpiCard(String title, String val, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  val,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDistrictBar(String district, double pct, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                district,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF334155),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 8,
            backgroundColor: const Color(0xFFF1F5F9),
            valueColor: const AlwaysStoppedAnimation(Color(0xFF0D6EFD)),
          ),
        ),
      ],
    );
  }

  Widget _buildAuditRow(
    String time,
    String user,
    String event,
    Color tagColor, {
    bool compact = false,
  }) {
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tagColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        user,
        style: TextStyle(
          color: tagColor,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      time,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    badge,
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  event,
                  style: const TextStyle(
                    color: Color(0xFF1E293B),
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Text(
                  time,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 10),
                badge,
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    event,
                    style: const TextStyle(
                      color: Color(0xFF1E293B),
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildSettingsWorkspace(BuildContext context) {
    return Container(
      color: const Color(0xFFF8FAFC),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D6EFD).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.settings_rounded,
                  color: Color(0xFF0D6EFD),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Console settings',
                    style: TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.2,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Alerts and map preferences for this workstation',
                    style: TextStyle(color: Color(0xFF475569), fontSize: 13),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          Expanded(
            child: ListView(
              children: [
                Material(
                  color: const Color(0xFFFFFFFF),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Audio and siren alerts',
                        style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Audible Siren on High Priority / Code 3 Reports',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Text(
                          'Plays command center alarm tone whenever urgent incidents are submitted',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF475569),
                          ),
                        ),
                        value: _sirenAlertsEnabled,
                        activeThumbColor: const Color(0xFF0D6EFD),
                        onChanged: (val) =>
                            setState(() => _sirenAlertsEnabled = val),
                      ),
                      const Divider(height: 20, color: Color(0xFFF1F5F9)),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Auto-Patch Radio Beep on Status Updates',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Text(
                          'Broadcasts audio ping on unit dispatch and ticket resolution',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF475569),
                          ),
                        ),
                        value: _radioPatchEnabled,
                        activeThumbColor: const Color(0xFF0D6EFD),
                        onChanged: (val) =>
                            setState(() => _radioPatchEnabled = val),
                      ),
                    ],
                  ),
                  ),
                ),
                const SizedBox(height: 16),

                Material(
                  color: const Color(0xFFFFFFFF),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Map preferences',
                        style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Auto-Center Map on Incident Selection',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Text(
                          'Smoothly pans spatial radar when selecting queue items',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF475569),
                          ),
                        ),
                        value: _autoCenterMap,
                        activeThumbColor: const Color(0xFF0D6EFD),
                        onChanged: (val) =>
                            setState(() => _autoCenterMap = val),
                      ),
                    ],
                  ),
                  ),
                ),
                const SizedBox(height: 16),

                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Terminal details',
                        style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Command Post Terminal',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'CDRRMO-ILO-WS03',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Radio Base Frequency',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'VHF 156.800 MHz (Ch 16)',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'CAD Engine Version',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'ADIANCE CAD Core v2.4.0',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Console preferences saved successfully!',
                              ),
                              backgroundColor: Color(0xFF10B981),
                            ),
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D6EFD),
                          foregroundColor: const Color(0xFFFFFFFF),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                        ),
                        child: const Text('Save Preferences'),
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

  void _showAddUnitDialog(BuildContext context) {
    final unitsRepo = context.read<FirebaseUnitsRepository>();
    final nameController = TextEditingController();
    final typeController = TextEditingController();
    final statusController = TextEditingController(text: 'Available');
    final locationController = TextEditingController();
    final crewController = TextEditingController();

    String selectedAgency = _agencies.first;
    IconData selectedIcon = Icons.directions_car_rounded;
    Color selectedColor = const Color(0xFF0D6EFD);

    final iconOptions = [
      {
        'icon': Icons.medical_services_rounded,
        'color': const Color(0xFFEF4444),
      },
      {
        'icon': Icons.local_fire_department_rounded,
        'color': const Color(0xFFF97316),
      },
      {'icon': Icons.local_police_rounded, 'color': const Color(0xFF3B82F6)},
      {
        'icon': Icons.health_and_safety_rounded,
        'color': const Color(0xFF10B981),
      },
      {'icon': Icons.bolt_rounded, 'color': const Color(0xFFF59E0B)},
      {'icon': Icons.add_box_rounded, 'color': const Color(0xFFE11D48)},
      {'icon': Icons.directions_car_rounded, 'color': const Color(0xFF0D6EFD)},
    ];

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Add Emergency Unit'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Unit Name *',
                    hintText: 'e.g., ICER Ambulance Alpha',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: typeController,
                  decoration: const InputDecoration(
                    labelText: 'Unit Type *',
                    hintText: 'e.g., Ambulance (Type 2)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedAgency,
                  decoration: const InputDecoration(
                    labelText: 'Agency *',
                    border: OutlineInputBorder(),
                  ),
                  items: _agencies
                      .map(
                        (agency) => DropdownMenuItem(
                          value: agency,
                          child: Text(agency),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => selectedAgency = value!),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: statusController,
                  decoration: const InputDecoration(
                    labelText: 'Status *',
                    hintText: 'Available / En Route / On Scene',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: locationController,
                  decoration: const InputDecoration(
                    labelText: 'Location *',
                    hintText: 'e.g., Gen Luna St. (42 km/h)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: crewController,
                  decoration: const InputDecoration(
                    labelText: 'Crew *',
                    hintText: 'e.g., Dr. Aranas, Paramedic Solis',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Unit Icon:',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: iconOptions.map((opt) {
                    final icon = opt['icon'] as IconData;
                    final color = opt['color'] as Color;
                    final isSelected =
                        icon == selectedIcon && color == selectedColor;
                    return InkWell(
                      onTap: () => setState(() {
                        selectedIcon = icon;
                        selectedColor = color;
                      }),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? color.withValues(alpha: 0.15)
                              : const Color(0xFFFFFFFF),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isSelected ? color : const Color(0xFFCBD5E1),
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: Icon(icon, color: color, size: 24),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (nameController.text.trim().isEmpty ||
                    typeController.text.trim().isEmpty ||
                    locationController.text.trim().isEmpty ||
                    crewController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Please fill all required fields'),
                      backgroundColor: Color(0xFFEF4444),
                    ),
                  );
                  return;
                }
                try {
                  await unitsRepo.addUnit(
                    name: nameController.text.trim(),
                    type: typeController.text.trim(),
                    agency: selectedAgency,
                    status: statusController.text.trim(),
                    location: locationController.text.trim(),
                    crew: crewController.text.trim(),
                    icon: selectedIcon,
                    color: selectedColor,
                  );
                  if (context.mounted) {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Unit added successfully!'),
                        backgroundColor: Color(0xFF10B981),
                      ),
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Failed to add unit: $e'),
                        backgroundColor: const Color(0xFFEF4444),
                      ),
                    );
                  }
                }
              },
              child: const Text('Add Unit'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportIncidentsToCSV(
    BuildContext context,
    List<IncidentModel> incidents,
  ) async {
    try {
      final csv = StringBuffer();
      csv.writeln(
        'ID,Reporter Name,Reporter Phone,Category,Description,Status,Priority,'
        'Assigned Agency,Assigned Responder,Barangay,City,Address,Latitude,Longitude,'
        'Created At,Updated At,Resolution Notes',
      );

      for (final inc in incidents) {
        csv.writeln(
          [
            _escapeCsv(inc.id),
            _escapeCsv(inc.reporterName),
            _escapeCsv(inc.reporterPhone),
            _escapeCsv(inc.category),
            _escapeCsv(inc.description),
            _escapeCsv(inc.status),
            _escapeCsv(inc.priority),
            _escapeCsv(inc.assignedAgency ?? ''),
            _escapeCsv(inc.assignedResponderId ?? ''),
            _escapeCsv(inc.barangay),
            _escapeCsv(inc.city),
            _escapeCsv(inc.address ?? ''),
            inc.latitude.toString(),
            inc.longitude.toString(),
            inc.createdAt.toIso8601String(),
            inc.updatedAt.toIso8601String(),
            _escapeCsv(inc.resolutionNotes ?? ''),
          ].join(','),
        );
      }

      final fileName =
          'incidents_export_${DateTime.now().toIso8601String().replaceAll(':', '-')}.csv';
      _downloadFile(fileName, csv.toString(), 'text/csv');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Exported ${incidents.length} incidents to $fileName',
            ),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  Future<void> _exportCallLogsToCSV(BuildContext context) async {
    try {
      final csv = StringBuffer();
      csv.writeln(
        'ID,Caller Name,Caller Phone,Category,Priority,Description,'
        'Dispatcher Name,Incident ID,Created At',
      );

      for (final log in _callLogs) {
        final createdAt = log['createdAt'] as Timestamp?;
        csv.writeln(
          [
            _escapeCsv(log['id'] as String? ?? ''),
            _escapeCsv(log['callerName'] as String? ?? ''),
            _escapeCsv(log['callerPhone'] as String? ?? ''),
            _escapeCsv(log['category'] as String? ?? ''),
            _escapeCsv(log['priority'] as String? ?? ''),
            _escapeCsv(log['description'] as String? ?? ''),
            _escapeCsv(log['dispatcherName'] as String? ?? ''),
            _escapeCsv(log['incidentId'] as String? ?? ''),
            createdAt != null ? createdAt.toDate().toIso8601String() : '',
          ].join(','),
        );
      }

      final fileName =
          'call_logs_export_${DateTime.now().toIso8601String().replaceAll(':', '-')}.csv';
      _downloadFile(fileName, csv.toString(), 'text/csv');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Exported ${_callLogs.length} call logs to $fileName',
            ),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  String _escapeCsv(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  void _downloadFile(String fileName, String content, String mimeType) {
    if (kIsWeb) {
      final bytes = utf8.encode(content);
      final blob = html.Blob([bytes], mimeType);
      final url = html.Url.createObjectUrlFromBlob(blob);
      html.AnchorElement(href: url)
        ..setAttribute('download', fileName)
        ..click();
      html.Url.revokeObjectUrl(url);
    } else {
      debugPrint('CSV content for $fileName:\n$content');
    }
  }
}
