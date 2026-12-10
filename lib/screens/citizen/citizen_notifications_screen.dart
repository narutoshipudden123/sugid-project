import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/constants.dart';
import '../../models/incident_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/incident_provider.dart';
import '../../services/js_bridge_service.dart';
import '../../widgets/incident_sync_banner.dart';
import '../../widgets/skeleton_loader.dart';

class CitizenNotificationsScreen extends StatelessWidget {
  const CitizenNotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final provider = context.watch<IncidentProvider>();
    final reports = user?.isCitizen == true
        ? provider.userReports(user!.uid)
        : <IncidentModel>[];
    final notifications = _reportNotifications(reports);
    final compact = MediaQuery.sizeOf(context).width < 500;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Report updates'),
        actions: [
          compact
              ? IconButton(
                  tooltip: 'Enable browser notifications',
                  onPressed: () => _enableNotifications(context),
                  icon: const Icon(Icons.notifications_active_outlined),
                )
              : TextButton.icon(
                  onPressed: () => _enableNotifications(context),
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text('Enable browser alerts'),
                ),
        ],
      ),
      body: Column(
        children: [
          const IncidentSyncBanner(),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: SkeletonFade(
                  child: !provider.hasLoadedIncidents && provider.usesFirebase
                      ? const NotificationSkeletonList(
                          key: ValueKey('notifications-skeleton'),
                        )
                      : notifications.isEmpty
                      ? _EmptyNotifications(
                          key: const ValueKey('notifications-empty'),
                          isSignedIn: user?.isCitizen == true,
                        )
                      : ListView.separated(
                          key: const ValueKey('notifications-list'),
                          padding: const EdgeInsets.all(16),
                          itemCount: notifications.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final notification = notifications[index];
                            return _NotificationCard(
                              notification: notification,
                              onTap: () {
                                provider.selectIncident(notification.incident);
                                Navigator.of(context)
                                    .pushNamed('/incident-detail');
                              },
                            );
                          },
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _enableNotifications(BuildContext context) {
    JsBridgeService.requestNotificationPermission();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'If prompted, allow browser notifications to receive live report updates while SUGID is open.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  List<_ReportNotification> _reportNotifications(List<IncidentModel> reports) {
    final notifications = <_ReportNotification>[];
    for (final report in reports) {
      if (report.statusHistory.isEmpty) {
        notifications.add(
          _ReportNotification(
            incident: report,
            status: AppConstants.statusPending,
            title: report.isServerConfirmed
                ? 'Report received'
                : 'Waiting for server confirmation',
            detail: report.isServerConfirmed
                ? 'Your ${report.category.toLowerCase()} report was received.'
                : 'This report is saved on this device and has not been confirmed by the server.',
            timestamp: report.createdAt,
            isConfirmed: report.isServerConfirmed,
          ),
        );
        continue;
      }
      for (final event in report.statusHistory) {
        final isInitialPending = event.status == AppConstants.statusPending;
        notifications.add(
          _ReportNotification(
            incident: report,
            status: event.status,
            title: isInitialPending
                ? (report.isServerConfirmed
                      ? 'Report received'
                      : 'Waiting for server confirmation')
                : _titleForStatus(event.status),
            detail: isInitialPending
                ? (report.isServerConfirmed
                      ? 'Your ${report.category.toLowerCase()} report was received by the Command Center.'
                      : 'This report is saved on this device. It has not reached the Command Center yet.')
                : (event.note?.trim().isNotEmpty == true
                      ? event.note!.trim()
                      : '${report.category} report ${report.id} is ${event.status.toLowerCase()}.'),
            timestamp: event.timestamp,
            isConfirmed: report.isServerConfirmed,
          ),
        );
      }
    }
    notifications.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return notifications;
  }

  String _titleForStatus(String status) {
    switch (status) {
      case AppConstants.statusVerified:
        return 'Report reviewed';
      case AppConstants.statusDispatched:
        return 'Responders assigned';
      case AppConstants.statusAcknowledged:
        return 'Agency acknowledged your report';
      case AppConstants.statusInProgress:
        return 'Response team update';
      case AppConstants.statusResolved:
        return 'Report resolved';
      case AppConstants.statusRejected:
        return 'Report not accepted';
      default:
        return 'Report status updated';
    }
  }
}

class _ReportNotification {
  const _ReportNotification({
    required this.incident,
    required this.status,
    required this.title,
    required this.detail,
    required this.timestamp,
    required this.isConfirmed,
  });

  final IncidentModel incident;
  final String status;
  final String title;
  final String detail;
  final DateTime timestamp;
  final bool isConfirmed;
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.notification, required this.onTap});

  final _ReportNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final localTimestamp = notification.timestamp.toLocal();
    final localizations = MaterialLocalizations.of(context);
    final date = localizations.formatMediumDate(localTimestamp);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(localTimestamp),
    );

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: notification.isConfirmed
                    ? const Color(0xFFEFF6FF)
                    : const Color(0xFFFFF7ED),
                child: Icon(
                  notification.isConfirmed
                      ? Icons.campaign_outlined
                      : Icons.cloud_off_outlined,
                  color: notification.isConfirmed
                      ? const Color(0xFF2563EB)
                      : const Color(0xFFC2410C),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      notification.title,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      notification.detail,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${notification.incident.category} · ${notification.incident.id} · $date, $time',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: const Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyNotifications extends StatelessWidget {
  const _EmptyNotifications({super.key, required this.isSignedIn});

  final bool isSignedIn;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.notifications_none_rounded,
          size: 48,
          color: Color(0xFF94A3B8),
        ),
        const SizedBox(height: 12),
        Text(
          isSignedIn ? 'No report updates yet' : 'Sign in to view your reports',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          isSignedIn
              ? 'Updates from the Command Center and responding agency will appear here.'
              : 'Report status notifications are available for the account that submitted them.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: const Color(0xFF64748B)),
        ),
      ],
    ),
  );
}
