import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/constants.dart';
import '../../models/incident_model.dart';
import '../../providers/incident_provider.dart';
import '../../widgets/app_nav_bar.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/skeleton_loader.dart';

class IncidentDetailScreen extends StatelessWidget {
  const IncidentDetailScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final incidentProvider = context.watch<IncidentProvider>();
    final incident = incidentProvider.selectedIncident;

    if (incident == null) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: const AppNavBar(),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.search_off_rounded, size: 48, color: Color(0xFF475569)),
              const SizedBox(height: 12),
              const Text('No Incident Selected', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pushReplacementNamed('/'),
                child: const Text('Back to Home Feed'),
              ),
            ],
          ),
        ),
      );
    }

    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final trimmedResolutionNotes = incident.resolutionNotes?.trim();
    final isRejected = incident.status == AppConstants.statusRejected;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: isCompact
          ? AppBar(
              title: Text(
                'Incident #${incident.id}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            )
          : const AppNavBar(),
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isCompact ? 16 : 24,
          vertical: isCompact ? 16 : 32,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (!isCompact) ...[
                      IconButton(
                        icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0066FF)),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        'Incident Tracking #${incident.id}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isCompact ? 18 : 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(status: incident.status, compact: isCompact),
                  ],
                ),
                const SizedBox(height: 24),

                _buildLifecycleStepper(incident),
                const SizedBox(height: 28),

                Container(
                  padding: EdgeInsets.all(isCompact ? 16 : 24),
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
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: incident.categoryColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(incident.categoryIcon, color: incident.categoryColor, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  incident.category.toUpperCase(),
                                  style: TextStyle(
                                    color: incident.categoryColor,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                Text(
                                  incident.barangay,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          PriorityBadge(priority: incident.priority),
                        ],
                      ),
                      const SizedBox(height: 18),

                      Row(
                        children: [
                          const Icon(Icons.location_on_rounded, color: Color(0xFF0066FF), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${incident.address ?? incident.barangay} (${incident.latitude.toStringAsFixed(4)}° N, ${incident.longitude.toStringAsFixed(4)}° E)',
                              style: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.event_outlined, color: Color(0xFF0066FF), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              incident.incidentTime != null
                                  ? 'Incident occurred: ${_formatDate(incident.incidentTime!)}'
                                  : 'Incident occurrence time unavailable',
                              key: const Key('detail-incident-occurred-time'),
                              style: const TextStyle(
                                color: Color(0xFF0F172A),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.schedule_outlined, color: Color(0xFF475569), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Reported to SUGID: ${_formatDate(incident.createdAt)}',
                              key: const Key('detail-incident-reported-time'),
                              style: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      const Text(
                        'REPORTED SITUATION:',
                        style: TextStyle(color: Color(0xFF0066FF), fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.8),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        incident.description,
                        style: const TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF0F172A)),
                      ),
                      const SizedBox(height: 18),

                      const Text(
                        'LOCATION MAP (MAPBOX LIVE SATELLITE & ROADS):',
                        style: TextStyle(color: Color(0xFF0066FF), fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.8),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.network(
                          AppConstants.getMapboxStaticUrl(
                            lat: incident.latitude,
                            lng: incident.longitude,
                            zoom: 15,
                            width: 700,
                            height: 220,
                          ),
                          height: 220,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return Container(
                              height: 160,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFFFF),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.location_on_rounded, color: Color(0xFF0066FF), size: 20),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      '${incident.barangay} (${incident.latitude.toStringAsFixed(4)}° N, ${incident.longitude.toStringAsFixed(4)}° E)',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Color(0xFF475569), fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 20),

                      if (incident.photoUrl != null) ...[
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'PHOTO EVIDENCE SUBMITTED BY CITIZEN:',
                                style: TextStyle(color: Color(0xFF0066FF), fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.8),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.shield_outlined, color: Color(0xFF10B981), size: 10),
                                  SizedBox(width: 3),
                                  Text(
                                    'Verified < 5MB',
                                    style: TextStyle(color: Color(0xFF10B981), fontSize: 9, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            incident.photoUrl!,
                            height: 260,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            loadingBuilder: (context, child, loadingProgress) {
                              if (loadingProgress == null) return child;
                              return const PhotoSkeleton(
                                height: 260,
                                label: 'Loading evidence photo...',
                                borderRadius: BorderRadius.all(
                                  Radius.circular(12),
                                ),
                              );
                            },
                            errorBuilder: (ctx, err, stack) => Container(
                              height: 180,
                              color: const Color(0xFF1E293B),
                              child: const Center(
                                child: Text('Evidence photo could not be loaded', style: TextStyle(color: Color(0xB3FFFFFF))),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],

                      if (incident.assignedAgency != null) ...[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.directions_car_filled_rounded, color: Color(0xFF38BDF8), size: 28),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Primary Responding Agency Deployed', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.w800, fontSize: 12)),
                                    Text(incident.assignedAgency!, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                    if (incident.assignedResponderId != null)
                                      Text('Unit Code: ${incident.assignedResponderId}', style: const TextStyle(color: Color(0xFF475569), fontSize: 12)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],

                      if (trimmedResolutionNotes != null &&
                          trimmedResolutionNotes.isNotEmpty) ...[
                        Container(
                          key: Key(
                            isRejected
                                ? 'incident-rejection-reason-card'
                                : 'incident-resolution-notes-card',
                          ),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isRejected
                                ? const Color(0xFFFEF2F2)
                                : const Color(0xFF047857).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isRejected
                                  ? const Color(0xFFDC2626).withValues(alpha: 0.4)
                                  : const Color(0xFF047857).withValues(alpha: 0.4),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    isRejected
                                        ? Icons.cancel_rounded
                                        : Icons.check_circle_rounded,
                                    color: isRejected
                                        ? const Color(0xFFB91C1C)
                                        : const Color(0xFF047857),
                                    size: 18,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      isRejected
                                          ? 'Rejection Reason'
                                          : 'Official Resolution Notes',
                                      style: TextStyle(
                                        color: isRejected
                                            ? const Color(0xFFB91C1C)
                                            : const Color(0xFF047857),
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                trimmedResolutionNotes,
                                style: const TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],

                      const Text(
                        'RESPONSE TIMELINE & ACTIONS LOG:',
                        style: TextStyle(color: Color(0xFF0066FF), fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.8),
                      ),
                      const SizedBox(height: 12),
                      ...incident.statusHistory.map((item) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                margin: const EdgeInsets.only(top: 4),
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(color: Color(0xFF0066FF), shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 2,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          _displayStatusLabel(item.status),
                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                        ),
                                        Text(
                                          'by ${item.changedByName}',
                                          style: const TextStyle(color: Color(0xFF475569), fontSize: 12),
                                        ),
                                      ],
                                    ),
                                    if (item.note != null && item.note!.trim().isNotEmpty)
                                      Text(item.note!, style: const TextStyle(color: Color(0xFF475569), fontSize: 12)),
                                    Text(_formatDate(item.timestamp), style: const TextStyle(color: Color(0xFF64748B), fontSize: 10)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _displayStatusLabel(String status) {
    if (status == AppConstants.statusInProgress) return 'In Progress';
    return status;
  }

  Widget _buildLifecycleStepper(IncidentModel inc) {
    if (inc.status == AppConstants.statusRejected) {
      return Container(
        key: const Key('incident-rejected-banner'),
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.45)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.cancel_rounded,
                color: Color(0xFFB91C1C),
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Report Rejected',
                    style: TextStyle(
                      color: Color(0xFFB91C1C),
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'This report was reviewed by the Command Center and rejected. Emergency dispatch was not initiated.',
                    style: TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    const steps = <({String status, String label})>[
      (status: AppConstants.statusPending, label: 'Pending'),
      (status: AppConstants.statusVerified, label: 'Verified'),
      (status: AppConstants.statusDispatched, label: 'Dispatched'),
      (status: AppConstants.statusAcknowledged, label: 'Acknowledged'),
      (status: AppConstants.statusInProgress, label: 'In Progress'),
      (status: AppConstants.statusResolved, label: 'Resolved'),
    ];
    final currentIdx = steps.indexWhere((step) => step.status == inc.status);
    final isResolvedTerminal = inc.status == AppConstants.statusResolved;

    return Container(
      key: const Key('incident-lifecycle-stepper'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isResolvedTerminal
              ? const Color(0xFF047857).withValues(alpha: 0.45)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isResolvedTerminal) ...[
            Container(
              key: const Key('incident-resolved-terminal-banner'),
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFF047857).withValues(alpha: 0.35),
                ),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.task_alt_rounded,
                    color: Color(0xFF047857),
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Incident Resolved — All response stages completed.',
                      style: TextStyle(
                        color: Color(0xFF047857),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 520) {
                return Column(
                  children: List.generate(steps.length, (stepIdx) {
                    final step = steps[stepIdx];
                    final isLast = stepIdx == steps.length - 1;
                    final isPastOrCurrent =
                        currentIdx >= 0 && currentIdx >= stepIdx;
                    final isCurrent = currentIdx == stepIdx;
                    final isCompleted =
                        (isPastOrCurrent && !isCurrent) ||
                        (isResolvedTerminal && isCurrent);
                    final accentColor = isResolvedTerminal
                        ? const Color(0xFF047857)
                        : const Color(0xFF0066FF);

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          children: [
                            _buildStepCircle(
                              stepIndex: stepIdx,
                              status: step.status,
                              isPastOrCurrent: isPastOrCurrent,
                              isCurrent: isCurrent,
                              isCompleted: isCompleted,
                              accentColor: accentColor,
                            ),
                            if (!isLast)
                              Container(
                                width: 3,
                                height: 18,
                                color: (currentIdx > stepIdx)
                                    ? accentColor
                                    : const Color(0xFFE2E8F0),
                              ),
                          ],
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    step.label,
                                    key: Key('lifecycle-step-label-${step.status}'),
                                    style: TextStyle(
                                      color: isCurrent
                                          ? accentColor
                                          : isCompleted
                                              ? const Color(0xFF0F172A)
                                              : const Color(0xFF475569),
                                      fontSize: 13,
                                      fontWeight: isCurrent
                                          ? FontWeight.w800
                                          : isCompleted
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (isCurrent)
                                  Text(
                                    isResolvedTerminal ? 'Completed' : 'Current',
                                    style: TextStyle(
                                      color: accentColor,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  }),
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: List.generate(steps.length * 2 - 1, (i) {
                  if (i.isOdd) {
                    final stepBefore = i ~/ 2;
                    final isDone = currentIdx > stepBefore;
                    final accentColor = isResolvedTerminal
                        ? const Color(0xFF047857)
                        : const Color(0xFF0066FF);
                    return Expanded(
                      child: Container(
                        margin: const EdgeInsets.only(top: 13),
                        height: 3,
                        color: isDone ? accentColor : const Color(0xFFE2E8F0),
                      ),
                    );
                  }

                  final stepIdx = i ~/ 2;
                  final step = steps[stepIdx];
                  final isPastOrCurrent =
                      currentIdx >= 0 && currentIdx >= stepIdx;
                  final isCurrent = currentIdx == stepIdx;
                  final isCompleted =
                      (isPastOrCurrent && !isCurrent) ||
                      (isResolvedTerminal && isCurrent);
                  final accentColor = isResolvedTerminal
                      ? const Color(0xFF047857)
                      : const Color(0xFF0066FF);

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildStepCircle(
                        stepIndex: stepIdx,
                        status: step.status,
                        isPastOrCurrent: isPastOrCurrent,
                        isCurrent: isCurrent,
                        isCompleted: isCompleted,
                        accentColor: accentColor,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        step.label,
                        key: Key('lifecycle-step-label-${step.status}'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: isCurrent
                              ? accentColor
                              : isCompleted
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFF475569),
                          fontSize: 11,
                          fontWeight: isCurrent
                              ? FontWeight.w800
                              : isCompleted
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                        ),
                      ),
                    ],
                  );
                }),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildStepCircle({
    required int stepIndex,
    required String status,
    required bool isPastOrCurrent,
    required bool isCurrent,
    required bool isCompleted,
    required Color accentColor,
  }) {
    return Container(
      key: Key('lifecycle-step-$status'),
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: isCompleted || isCurrent ? accentColor : const Color(0xFFFFFFFF),
        shape: BoxShape.circle,
        border: Border.all(
          color: isPastOrCurrent ? accentColor : const Color(0xFFE2E8F0),
          width: 2,
        ),
      ),
      child: Center(
        child: isCompleted
            ? const Icon(Icons.check, size: 15, color: Color(0xFFFFFFFF))
            : Text(
                '${stepIndex + 1}',
                style: TextStyle(
                  color: isCurrent ? const Color(0xFFFFFFFF) : const Color(0xFF475569),
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
      ),
    );
  }

  String _formatDate(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} at ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
