import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/constants.dart';
import '../../models/incident_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/incident_provider.dart';
import '../../widgets/live_map_canvas.dart';
import '../../widgets/incident_sync_banner.dart';
import '../../widgets/skeleton_loader.dart';

typedef AgencyMapBuilder =
    Widget Function(
      List<IncidentModel> incidents,
      IncidentModel? selectedIncident,
      ValueChanged<IncidentModel> onSelectIncident,
    );

class AgencyDashboard extends StatefulWidget {
  const AgencyDashboard({super.key, this.mapBuilder});

  @visibleForTesting
  final AgencyMapBuilder? mapBuilder;

  @override
  State<AgencyDashboard> createState() => _AgencyDashboardState();
}

class _AgencyDashboardState extends State<AgencyDashboard> {
  IncidentModel? _selectedIncident;
  String _searchQuery = '';
  String _mobileView = 'map';
  bool _isUpdatingIncident = false;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    if (user?.isAgency != true || user?.isActive != true) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(title: const Text('Agency access unavailable')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Sign in with an authorized agency account to view assigned incidents.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final agencyName = user?.department?.trim();
    if (agencyName == null ||
        agencyName.isEmpty ||
        !AppConstants.isCanonicalAgency(agencyName)) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(title: const Text('Agency access unavailable')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Your agency account is missing a recognized assigned agency. Contact the SUGID administrator.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final incidentProvider = context.watch<IncidentProvider>();
    final incidents = incidentProvider.allIncidents
        .where((incident) => incident.assignedAgency == agencyName)
        .toList(growable: false);
    final filteredIncidents = incidents
        .where(
          (incident) =>
              incident.id.toLowerCase().contains(_searchQuery.toLowerCase()) ||
              incident.category.toLowerCase().contains(
                _searchQuery.toLowerCase(),
              ) ||
              incident.address?.toLowerCase().contains(
                    _searchQuery.toLowerCase(),
                  ) ==
                  true ||
              incident.barangay.toLowerCase().contains(
                _searchQuery.toLowerCase(),
              ),
        )
        .toList(growable: false);
    final selectedIncident =
        incidents.any((incident) => incident.id == _selectedIncident?.id)
        ? incidents.firstWhere(
            (incident) => incident.id == _selectedIncident!.id,
          )
        : (incidents.isEmpty ? null : incidents.first);

    final screenWidth = MediaQuery.sizeOf(context).width;
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Column(
        children: [
          _AgencyHeader(
            agencyName: agencyName,
            staffName: auth.currentUser?.fullName ?? 'Agency responder',
            assignedCount: incidents.length,
            width: screenWidth,
            onSignOut: () async {
              try {
                await auth.logout();
                if (context.mounted) {
                  Navigator.of(context)
                      .pushNamedAndRemoveUntil('/portal/login', (route) => false);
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
          const IncidentSyncBanner(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 920) {
                  return Row(
                    children: [
                      SizedBox(
                        width: 360,
                        child: _IncidentQueue(
                          agencyName: agencyName,
                          incidents: filteredIncidents,
                          selectedIncident: selectedIncident,
                          searchQuery: _searchQuery,
                          onSearchChanged: (value) =>
                              setState(() => _searchQuery = value),
                          onSelect: (incident) =>
                              setState(() => _selectedIncident = incident),
                        ),
                      ),
                      Expanded(
                        child: _ResponseWorkspace(
                          agencyName: agencyName,
                          incidents: incidents,
                          selectedIncident: selectedIncident,
                          isUpdating: _isUpdatingIncident,
                          mapBuilder: widget.mapBuilder,
                          onSelectIncident: (incident) =>
                              setState(() => _selectedIncident = incident),
                          onUpdate: (status, note) async {
                            if (selectedIncident != null) {
                              await _updateIncident(
                                context,
                                selectedIncident,
                                status,
                                note,
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  );
                }

                return Column(
                  children: [
                    _MobileWorkspaceTabs(
                      selectedView: _mobileView,
                      incidentCount: incidents.length,
                      onChanged: (view) => setState(() => _mobileView = view),
                    ),
                    Expanded(
                      child: _mobileView == 'queue'
                          ? _IncidentQueue(
                              agencyName: agencyName,
                              incidents: filteredIncidents,
                              selectedIncident: selectedIncident,
                              searchQuery: _searchQuery,
                              onSearchChanged: (value) =>
                                  setState(() => _searchQuery = value),
                              onSelect: (incident) => setState(() {
                                _selectedIncident = incident;
                                _mobileView = 'map';
                              }),
                            )
                          : _ResponseWorkspace(
                              agencyName: agencyName,
                              incidents: incidents,
                              selectedIncident: selectedIncident,
                              isUpdating: _isUpdatingIncident,
                              mapBuilder: widget.mapBuilder,
                              onSelectIncident: (incident) =>
                                  setState(() => _selectedIncident = incident),
                              onUpdate: (status, note) async {
                                if (selectedIncident != null) {
                                  await _updateIncident(
                                    context,
                                    selectedIncident,
                                    status,
                                    note,
                                  );
                                }
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _updateIncident(
    BuildContext context,
    IncidentModel incident,
    String status,
    String note,
  ) async {
    if (!mounted || _isUpdatingIncident) return;
    final user = context.read<AuthProvider>().currentUser;
    setState(() => _isUpdatingIncident = true);
    try {
      await context.read<IncidentProvider>().updateStatus(
        incident.id,
        status,
        user?.fullName ?? 'Agency responder',
        notes: note.isEmpty ? null : note,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Incident ${incident.id} updated: $status.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not update incident: $error'),
          backgroundColor: const Color(0xFFC62828),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isUpdatingIncident = false);
      }
    }
  }
}

class _AgencyHeader extends StatelessWidget {
  const _AgencyHeader({
    required this.agencyName,
    required this.staffName,
    required this.assignedCount,
    required this.width,
    required this.onSignOut,
  });

  final String agencyName;
  final String staffName;
  final int assignedCount;
  final double width;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final compact = width < 700;
    return Container(
      height: 60,
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 18),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFFFF),
        border: Border(
          bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1.5),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE2E8F0)),
              borderRadius: BorderRadius.circular(7),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: Image.asset(
                'assets/images/logo.png',
                width: 24,
                height: 24,
                fit: BoxFit.contain,
              ),
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'SUGID',
            style: TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 16,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.3,
            ),
          ),
          if (!compact) ...[
            const SizedBox(width: 7),
            const Text(
              'RESPONSE',
              style: TextStyle(
                color: Color(0xFF64748B),
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
          ],
          const SizedBox(width: 12),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                agencyName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF1D4ED8),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const Spacer(),
          if (width >= 850) ...[
            const Icon(Icons.wifi_rounded, size: 16, color: Color(0xFF059669)),
            const SizedBox(width: 5),
            Text(
              '$assignedCount LIVE ASSIGNMENTS',
              style: const TextStyle(
                color: Color(0xFF047857),
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 14),
            Container(width: 1, height: 22, color: const Color(0xFFE2E8F0)),
            const SizedBox(width: 14),
          ],
          CircleAvatar(
            radius: 15,
            backgroundColor: const Color(0xFF0D6EFD),
            child: Text(
              staffName.isEmpty ? 'S' : staffName.substring(0, 1).toUpperCase(),
              style: const TextStyle(
                color: Color(0xFFFFFFFF),
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (width >= 760) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                staffName,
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
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Sign out',
            onPressed: onSignOut,
            icon: const Icon(
              Icons.logout_rounded,
              color: Color(0xFFDC2626),
              size: 19,
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileWorkspaceTabs extends StatelessWidget {
  const _MobileWorkspaceTabs({
    required this.selectedView,
    required this.incidentCount,
    required this.onChanged,
  });

  final String selectedView;
  final int incidentCount;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
    child: SegmentedButton<String>(
      segments: [
        const ButtonSegment(
          value: 'map',
          icon: Icon(Icons.map_outlined),
          label: Text('Map'),
        ),
        ButtonSegment(
          value: 'queue',
          icon: const Icon(Icons.list_alt_rounded),
          label: Text('Assigned ($incidentCount)'),
        ),
      ],
      selected: {selectedView},
      onSelectionChanged: (selection) => onChanged(selection.first),
    ),
  );
}

class _IncidentQueue extends StatelessWidget {
  const _IncidentQueue({
    required this.agencyName,
    required this.incidents,
    required this.selectedIncident,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onSelect,
  });

  final String agencyName;
  final List<IncidentModel> incidents;
  final IncidentModel? selectedIncident;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<IncidentModel> onSelect;

  @override
  Widget build(BuildContext context) {
    final incidentProvider = context.watch<IncidentProvider>();
    final isLoading =
        incidentProvider.usesFirebase && !incidentProvider.hasLoadedIncidents;
    return Container(
    decoration: const BoxDecoration(
      color: Color(0xFFFFFFFF),
      border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
    ),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Assigned to $agencyName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${incidents.length} LIVE',
                      style: const TextStyle(
                        color: Color(0xFF047857),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                onChanged: onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Search assigned incidents',
                  prefixIcon: const Icon(Icons.search_rounded, size: 19),
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SkeletonFade(
            child: isLoading
                ? const IncidentCardSkeletonList(
                    key: ValueKey('agency-queue-skeleton'),
                    itemCount: 4,
                    compact: true,
                    shrinkWrap: false,
                    padding: EdgeInsets.all(10),
                  )
                : incidents.isEmpty
                ? (searchQuery.trim().isNotEmpty
                      ? Center(
                          key: const ValueKey('agency-queue-no-match'),
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(
                              'No assigned incidents match "$searchQuery".',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Color(0xFF64748B)),
                            ),
                          ),
                        )
                      : _EmptyAgencyState(
                          key: const ValueKey('agency-queue-empty'),
                          agencyName: agencyName,
                        ))
                : ListView.separated(
                    key: const ValueKey('agency-queue-list'),
                    padding: const EdgeInsets.all(10),
                    itemCount: incidents.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final incident = incidents[index];
                      final selected = incident.id == selectedIncident?.id;
                    return Material(
                      color: selected
                          ? const Color(0xFFEFF6FF)
                          : const Color(0x00000000),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: () => onSelect(incident),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 19,
                                backgroundColor: incident.categoryColor
                                    .withValues(alpha: 0.12),
                                child: Icon(
                                  incident.categoryIcon,
                                  color: incident.categoryColor,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${incident.category} · ${incident.id}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      incident.address ?? incident.barangay,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Text(
                                          incident.status,
                                          style: TextStyle(
                                            color: incident.isHighPriority
                                                ? const Color(0xFFB91C1C)
                                                : const Color(0xFF475569),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: incident.priorityBgColor,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            incident.priority,
                                            style: TextStyle(
                                              color: incident.priorityColor,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Color(0xFF94A3B8),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
          ),
        ),
      ],
    ),
  );
  }
}

class _ResponseWorkspace extends StatelessWidget {
  const _ResponseWorkspace({
    required this.agencyName,
    required this.incidents,
    required this.selectedIncident,
    required this.isUpdating,
    required this.onSelectIncident,
    required this.onUpdate,
    this.mapBuilder,
  });

  final String agencyName;
  final List<IncidentModel> incidents;
  final IncidentModel? selectedIncident;
  final bool isUpdating;
  final ValueChanged<IncidentModel> onSelectIncident;
  final Future<void> Function(String status, String note) onUpdate;
  final AgencyMapBuilder? mapBuilder;

  @override
  Widget build(BuildContext context) {
    final mapWidget =
        mapBuilder?.call(incidents, selectedIncident, onSelectIncident) ??
        LiveMapCanvas(
          incidents: incidents,
          selectedIncident: selectedIncident,
          onSelectIncident: onSelectIncident,
        );

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.map_outlined, color: Color(0xFF2563EB)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Agency response map',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              if (selectedIncident != null)
                Text(
                  selectedIncident!.status,
                  style: const TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (incidents.isEmpty)
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _EmptyAgencyState(agencyName: agencyName),
              ),
            )
          else
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 260,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: mapWidget,
                      ),
                    ),
                    if (selectedIncident != null) ...[
                      const SizedBox(height: 12),
                      _IncidentDetailsCard(incident: selectedIncident!),
                      const SizedBox(height: 12),
                      _ResponseActions(
                        incident: selectedIncident!,
                        isUpdating: isUpdating,
                        onUpdate: onUpdate,
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _IncidentDetailsCard extends StatelessWidget {
  const _IncidentDetailsCard({required this.incident});

  final IncidentModel incident;

  static bool _isValidNetworkPhotoUrl(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  static String _formatTimestamp(DateTime timestamp) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final local = timestamp.toLocal();
    final hour12 = local.hour == 0
        ? 12
        : (local.hour > 12 ? local.hour - 12 : local.hour);
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${months[local.month - 1]} ${local.day}, ${local.year} · $hour12:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    final trimmedDescription = incident.description.trim();
    final trimmedReporterName = incident.reporterName.trim();
    final trimmedReporterPhone = incident.reporterPhone.trim();
    final trimmedResponderId = incident.assignedResponderId?.trim();
    final trimmedResolutionNotes = incident.resolutionNotes?.trim();
    final hasValidPhoto = _isValidNetworkPhotoUrl(incident.photoUrl);

    return Card(
      key: const Key('agency-incident-details-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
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
                        '${incident.category} · ${incident.id}',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        incident.address?.trim().isNotEmpty == true
                            ? '${incident.address!.trim()} (${incident.barangay})'
                            : incident.barangay,
                        style: const TextStyle(
                          color: Color(0xFF475569),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  key: const Key('agency-incident-priority-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: incident.priorityBgColor,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: incident.priorityColor.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    '${incident.priority} Priority',
                    style: TextStyle(
                      color: incident.priorityColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Incident description',
              style: TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              trimmedDescription.isNotEmpty
                  ? trimmedDescription
                  : 'No description provided.',
              style: const TextStyle(
                color: Color(0xFF334155),
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Evidence photo',
              style: TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: hasValidPhoto
                  ? Image.network(
                      incident.photoUrl!.trim(),
                      key: const Key('agency-incident-photo'),
                      width: double.infinity,
                      height: 220,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, loadingProgress) {
                        if (loadingProgress == null) return child;
                        return const PhotoSkeleton(
                          height: 220,
                          label: 'Loading evidence photo...',
                        );
                      },
                      errorBuilder: (context, error, stackTrace) =>
                          _PhotoUnavailableBox(
                            icon: Icons.broken_image_outlined,
                            message: 'Evidence photo could not be loaded.',
                          ),
                    )
                  : const _PhotoUnavailableBox(
                      icon: Icons.image_not_supported_outlined,
                      message: 'No evidence photo available.',
                    ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 16,
              runSpacing: 10,
              children: [
                _DetailInfoTile(
                  icon: Icons.person_outline_rounded,
                  label: 'Reporter',
                  value: trimmedReporterName.isNotEmpty
                      ? trimmedReporterName
                      : 'Unavailable',
                ),
                _DetailInfoTile(
                  icon: Icons.phone_outlined,
                  label: 'Contact number',
                  value: trimmedReporterPhone.isNotEmpty
                      ? trimmedReporterPhone
                      : 'Unavailable',
                ),
                if (trimmedResponderId != null &&
                    trimmedResponderId.isNotEmpty)
                  _DetailInfoTile(
                    icon: Icons.local_shipping_outlined,
                    label: 'Assigned unit / responder',
                    value: trimmedResponderId,
                  ),
                _DetailInfoTile(
                  key: const Key('agency-incident-occurred-time'),
                  icon: Icons.event_outlined,
                  label: 'Incident occurred',
                  value: incident.incidentTime != null
                      ? _formatTimestamp(incident.incidentTime!)
                      : 'Incident occurrence time unavailable',
                ),
                _DetailInfoTile(
                  key: const Key('agency-incident-reported-time'),
                  icon: Icons.schedule_outlined,
                  label: 'Reported to SUGID',
                  value: _formatTimestamp(incident.createdAt),
                ),
              ],
            ),
            if (trimmedResolutionNotes != null &&
                trimmedResolutionNotes.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text(
                'Resolution notes',
                style: TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                trimmedResolutionNotes,
                style: const TextStyle(
                  color: Color(0xFF334155),
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            const Text(
              'Status history',
              style: TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            if (incident.statusHistory.isEmpty)
              const Text(
                'No status updates recorded yet.',
                style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
              )
            else
              Column(
                children: incident.statusHistory.map((item) {
                  final trimmedNote = item.note?.trim();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Icon(
                            Icons.circle,
                            size: 8,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    item.status,
                                    style: const TextStyle(
                                      color: Color(0xFF0F172A),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    item.changedByName,
                                    style: const TextStyle(
                                      color: Color(0xFF475569),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    _formatTimestamp(item.timestamp),
                                    style: const TextStyle(
                                      color: Color(0xFF64748B),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                              if (trimmedNote != null &&
                                  trimmedNote.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  trimmedNote,
                                  style: const TextStyle(
                                    color: Color(0xFF334155),
                                    fontSize: 12,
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
          ],
        ),
      ),
    );
  }
}

class _PhotoUnavailableBox extends StatelessWidget {
  const _PhotoUnavailableBox({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    height: 140,
    color: const Color(0xFFF1F5F9),
    alignment: Alignment.center,
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: const Color(0xFF64748B), size: 28),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
        ),
      ],
    ),
  );
}

class _DetailInfoTile extends StatelessWidget {
  const _DetailInfoTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 160),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: const Color(0xFF475569)),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ResponseActions extends StatelessWidget {
  const _ResponseActions({
    required this.incident,
    required this.isUpdating,
    required this.onUpdate,
  });

  final IncidentModel incident;
  final bool isUpdating;
  final Future<void> Function(String status, String note) onUpdate;

  @override
  Widget build(BuildContext context) {
    final actions = switch (incident.status) {
      'Dispatched' => [_ResponseAction('Acknowledge', 'Acknowledged', false)],
      'Acknowledged' => [
        _ResponseAction('Start response', 'InProgress', false),
      ],
      'InProgress' => [
        _ResponseAction('Add progress note', 'InProgress', true),
        _ResponseAction('Resolve incident', 'Resolved', true),
      ],
      _ => const <_ResponseAction>[],
    };
    if (actions.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Response updates',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                if (isUpdating)
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Saving update...',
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
            const SizedBox(height: 6),
            const Text(
              'Updates are visible to the dispatcher and reporting citizen.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: actions
                  .map(
                    (action) => FilledButton.tonal(
                      onPressed: isUpdating
                          ? null
                          : () async {
                              final note = await _askForNote(
                                context,
                                action.label,
                                noteRequired: action.requiresNote,
                              );
                              if (note != null) {
                                await onUpdate(action.status, note);
                              }
                            },
                      child: Text(action.label),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _askForNote(
    BuildContext context,
    String action, {
    required bool noteRequired,
  }) => showDialog<String>(
    context: context,
    builder: (dialogContext) =>
        _ResponseNoteDialog(action: action, noteRequired: noteRequired),
  );
}

class _ResponseNoteDialog extends StatefulWidget {
  const _ResponseNoteDialog({required this.action, required this.noteRequired});

  final String action;
  final bool noteRequired;

  @override
  State<_ResponseNoteDialog> createState() => _ResponseNoteDialogState();
}

class _ResponseNoteDialogState extends State<_ResponseNoteDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.action),
    content: TextField(
      controller: _controller,
      autofocus: true,
      minLines: 2,
      maxLines: 4,
      decoration: InputDecoration(
        labelText: widget.noteRequired
            ? 'Required response note'
            : 'Optional note',
        hintText: 'Share a concise update with the dispatcher and citizen.',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final value = _controller.text.trim();
          if (widget.noteRequired && value.isEmpty) return;
          Navigator.pop(context, value);
        },
        child: const Text('Save update'),
      ),
    ],
  );
}

class _ResponseAction {
  const _ResponseAction(this.label, this.status, this.requiresNote);

  final String label;
  final String status;
  final bool requiresNote;
}

class _EmptyAgencyState extends StatelessWidget {
  const _EmptyAgencyState({super.key, required this.agencyName});

  final String agencyName;

  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xFFE2E8F0),
    alignment: Alignment.center,
    padding: const EdgeInsets.all(20),
    child: Text(
      'No incidents assigned to $agencyName yet.',
      textAlign: TextAlign.center,
    ),
  );
}
