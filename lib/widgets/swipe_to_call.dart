import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../services/js_bridge_service.dart';

class SwipeToCall extends StatefulWidget {
  final VoidCallback? onSwiped;

  const SwipeToCall({super.key, this.onSwiped});

  @override
  State<SwipeToCall> createState() => _SwipeToCallState();
}

class _SwipeToCallState extends State<SwipeToCall> with SingleTickerProviderStateMixin {
  double _dragPosition = 0.0;
  bool _isTriggered = false;
  late AnimationController _pulseController;

  static const double _thumbWidth = 56.0;
  static const double _trackHeight = 56.0;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details, double maxDrag) {
    if (_isTriggered) return;
    setState(() {
      _dragPosition = (_dragPosition + details.delta.dx).clamp(0.0, maxDrag);
    });
  }

  void _onDragEnd(DragEndDetails details, double maxDrag) {
    if (_isTriggered) return;
    if (_dragPosition >= maxDrag * 0.75) {
      setState(() {
        _dragPosition = maxDrag;
        _isTriggered = true;
      });
      _triggerEmergencyCall();
    } else {
      setState(() {
        _dragPosition = 0.0;
      });
    }
  }

  void _triggerEmergencyCall() {
    JsBridgeService.playEmergencyTone('alarm');
    widget.onSwiped?.call();
    _showEmergencyCallDialog();

    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() {
          _dragPosition = 0.0;
          _isTriggered = false;
        });
      }
    });
  }

  void _showEmergencyCallDialog() {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: AppTheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppTheme.fireRed, width: 2),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: AppTheme.fireGradient,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.fireRed.withValues(alpha: 0.5),
                      blurRadius: 16,
                    ),
                  ],
                ),
                child: const Icon(Icons.phone_in_talk_rounded, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CONNECTING 911 EMERGENCY',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppTheme.fireRed, letterSpacing: 0.5),
                    ),
                    Text(
                      'Iloilo City Command & Dispatch',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.fireRed.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.fireRed.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: AppTheme.fireRed, size: 20),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Direct hotline line initialized. Tap any agency below to connect instantly:',
                          style: TextStyle(fontSize: 12, color: AppTheme.textMain),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _callOptionTile(
                  title: '911 National Emergency',
                  subtitle: 'Direct Emergency Dispatch',
                  number: '911',
                  isPrimary: true,
                ),
                const SizedBox(height: 8),
                _callOptionTile(
                  title: 'CDRRMO Iloilo Operations Center',
                  subtitle: 'Local Disaster & Flood Response',
                  number: '(033) 333-2333',
                ),
                const SizedBox(height: 8),
                _callOptionTile(
                  title: 'BFP Iloilo Fire Department',
                  subtitle: 'Fire & Rescue Unit',
                  number: '(033) 337-3011',
                ),
                const SizedBox(height: 8),
                _callOptionTile(
                  title: 'ICER Emergency Ambulance',
                  subtitle: 'Medical & Paramedic Unit',
                  number: '(033) 335-0818',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close Hotline Panel', style: TextStyle(color: AppTheme.textMuted)),
            ),
          ],
        );
      },
    );
  }

  Widget _callOptionTile({
    required String title,
    required String subtitle,
    required String number,
    bool isPrimary = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isPrimary ? AppTheme.fireRed.withValues(alpha: 0.15) : AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isPrimary ? AppTheme.fireRed : AppTheme.border,
          width: isPrimary ? 1.5 : 1,
        ),
      ),
      child: ListTile(
        dense: true,
        onTap: () {
          JsBridgeService.callEmergencyNumber(number);
          Navigator.of(context).pop();
        },
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: isPrimary ? AppTheme.fireRed : AppTheme.surface,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.call_rounded, color: isPrimary ? Colors.white : AppTheme.primary, size: 16),
        ),
        title: Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: isPrimary ? Colors.white : AppTheme.textMain)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isPrimary ? AppTheme.fireRed : AppTheme.primary.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            number,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12,
              color: isPrimary ? Colors.white : AppTheme.primary,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final trackWidth = constraints.maxWidth;
        final maxDrag = trackWidth - _thumbWidth - 8;

        final progress = maxDrag > 0 ? (_dragPosition / maxDrag).clamp(0.0, 1.0) : 0.0;

        return Container(
          height: _trackHeight,
          decoration: BoxDecoration(
            color: const Color(0xFF160B0E),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color: Color.lerp(
                AppTheme.fireRed.withValues(alpha: 0.5),
                AppTheme.fireRed,
                _pulseController.value,
              )!,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.fireRed.withValues(alpha: 0.2 + _pulseController.value * 0.15),
                blurRadius: 14,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                width: _dragPosition + _thumbWidth,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppTheme.fireRed.withValues(alpha: 0.4),
                      AppTheme.fireRed.withValues(alpha: 0.8),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(30),
                ),
              ),

              Center(
                child: Opacity(
                  opacity: (1.0 - progress * 1.5).clamp(0.0, 1.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'SWIPE TO CALL 911',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.double_arrow_rounded,
                        color: Colors.white.withValues(alpha: 0.8),
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),

              Positioned(
                left: 4 + _dragPosition,
                child: GestureDetector(
                  onHorizontalDragUpdate: (details) => _onDragUpdate(details, maxDrag),
                  onHorizontalDragEnd: (details) => _onDragEnd(details, maxDrag),
                  child: Container(
                    width: _thumbWidth,
                    height: _thumbWidth - 8,
                    decoration: BoxDecoration(
                      gradient: AppTheme.fireGradient,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.fireRed.withValues(alpha: 0.6),
                          blurRadius: 12,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        _isTriggered ? Icons.check : Icons.call,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
