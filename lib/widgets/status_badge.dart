import 'package:flutter/material.dart';
import '../config/constants.dart';
import '../config/theme.dart';

class StatusBadge extends StatelessWidget {
  final String status;
  final bool compact;

  const StatusBadge({
    super.key,
    required this.status,
    this.compact = false,
  });

  Color _getStatusColor() {
    switch (status) {
      case AppConstants.statusPending:
        return AppTheme.hazardOrange;
      case AppConstants.statusVerified:
        return const Color(0xFF38BDF8);
      case AppConstants.statusDispatched:
        return const Color(0xFF818CF8);
      case AppConstants.statusAcknowledged:
        return const Color(0xFF0EA5E9);
      case AppConstants.statusInProgress:
        return const Color(0xFFF97316);
      case AppConstants.statusResolved:
        return AppTheme.successGreen;
      case AppConstants.statusRejected:
      default:
        return const Color(0xFF64748B);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _getStatusColor();

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 12,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 1),
      ),
      child: Semantics(
        button: true,
        container: true,
        label: status.toUpperCase(),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () {},
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: compact ? 6 : 8,
                  height: compact ? 6 : 8,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.6),
                        blurRadius: 6,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  status.toUpperCase(),
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: compact ? 10 : 12,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PriorityBadge extends StatelessWidget {
  final String priority;

  const PriorityBadge({super.key, required this.priority});

  Color _getPriorityColor() {
    switch (priority) {
      case AppConstants.priorityUrgent:
      case 'High':
        return AppTheme.fireRed;
      case AppConstants.priorityStandard:
      default:
        return const Color(0xFF38BDF8);
    }
  }

  double _getMinTouchSize() => 48.0;

  @override
  Widget build(BuildContext context) {
    final color = _getPriorityColor();
    final isHigh = priority == 'High' || priority == AppConstants.priorityUrgent;
    final double contentHeight = 30.0;
    final double paddingVertical = (_getMinTouchSize() - contentHeight) / 2;
    final double paddingHorizontal = _getMinTouchSize() / 3;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: paddingHorizontal,
        vertical: paddingVertical,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 1),
      ),
      child: Semantics(
        button: true,
        container: true,
        label: '$priority status',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {},
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isHigh ? Icons.error_rounded : Icons.info_outline_rounded,
                  size: 14,
                  color: color,
                ),
                const SizedBox(width: 4),
                Text(
                  priority,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
